package com.trako.services.transactions;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.trako.dtos.SplitSnapshot;
import com.trako.dtos.TransactionFieldChangeDTO;
import com.trako.dtos.TransactionHistoryDTO;
import com.trako.dtos.TransactionHistoryPageDTO;
import com.trako.dtos.TransactionSnapshot;
import com.trako.entities.Account;
import com.trako.entities.Category;
import com.trako.entities.Split;
import com.trako.entities.Transaction;
import com.trako.entities.TransactionHistory;
import com.trako.enums.HistoryOperation;
import com.trako.enums.TransactionDbType;
import com.trako.exceptions.NotFoundException;
import com.trako.repositories.AccountRepository;
import com.trako.repositories.CategoryRepository;
import com.trako.repositories.ContactRepository;
import com.trako.repositories.SplitRepository;
import com.trako.repositories.TransactionHistoryRepository;
import com.trako.repositories.TransactionRepository;
import com.trako.services.SplitService;
import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceContext;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Function;
import java.util.stream.Collectors;

/**
 * Records a snapshot of a transaction before every change and rolls changes back on request.
 *
 * <p>This is the backing store for the "change history / recycle bin": a DELETE snapshot lets a
 * deleted transaction be restored, and an UPDATE snapshot lets a bad edit be rolled back. For
 * transfers, both linked sides are captured in a single entry so a revert restores both together.
 */
@Service
public class TransactionHistoryService {

    private static final Logger logger = LoggerFactory.getLogger(TransactionHistoryService.class);

    @Autowired
    private TransactionHistoryRepository historyRepository;

    @Autowired
    private TransactionRepository transactionRepository;

    @Autowired
    private SplitRepository splitRepository;

    @Autowired
    private SplitService splitService;

    @Autowired
    private ContactRepository contactRepository;

    @Autowired
    private AccountRepository accountRepository;

    @Autowired
    private CategoryRepository categoryRepository;

    @Autowired
    private TransactionValidationService validationService;

    @Autowired
    private ObjectMapper objectMapper;

    @PersistenceContext
    private EntityManager entityManager;

    // ==================== Recording ====================

    /**
     * Records a history entry for a change. {@code unit} is the set of transactions affected by one
     * user action — one for a regular transaction, both linked sides for a transfer. The
     * {@code primary} transaction is the one the user acted on (used as the entry's {@code transaction_id}).
     */
    @Transactional
    public void record(String userId, HistoryOperation operation, Transaction primary, List<Transaction> unit) {
        List<TransactionSnapshot> snapshots = new ArrayList<>(unit.size());
        for (Transaction t : unit) {
            snapshots.add(toSnapshot(t));
        }

        TransactionHistory entry = new TransactionHistory();
        entry.setUserId(userId);
        entry.setTransactionId(primary.getId());
        entry.setOperation(operation.name());
        entry.setLinkedTransactionId(primary.getLinkedTransactionId());
        entry.setChangedAt(new Date());
        entry.setSnapshot(serialize(snapshots));
        historyRepository.save(entry);
    }

    private TransactionSnapshot toSnapshot(Transaction t) {
        List<Split> current = splitRepository.findByTransactionId(t.getId());
        // Only read here. If they stayed attached, Hibernate would refuse to delete their transaction.
        current.forEach(entityManager::detach);
        List<SplitSnapshot> splits = current.stream()
                .map(s -> new SplitSnapshot(s.getUserId(), s.getAmount(), s.getContactId(), s.getSettledAt(), s.getIsSettled(),
                        s.getWeight(), s.getTotalWeight()))
                .collect(Collectors.toList());
        return new TransactionSnapshot(
                t.getId(),
                t.getTransactionType() != null ? t.getTransactionType().getValue() : null,
                t.getName(),
                t.getComments(),
                t.getDate(),
                t.getOriginalCurrency(),
                t.getOriginalAmount(),
                t.getExchangeRate(),
                t.getAccountId(),
                t.getCategoryId(),
                t.getIsCountable(),
                t.getLinkedTransactionId(),
                splits
        );
    }

    // ==================== Reading ====================

    /**
     * A transaction's change timeline (most recent first). Each UPDATE entry carries a field-level
     * diff of what that edit changed (before → after), including the transaction type, so the UI can
     * show more than just "updated". The "after" state of an edit is the state captured just before
     * the next change (or the current live transaction for the most recent edit).
     */
    public List<TransactionHistoryDTO> listForTransaction(String userId, Long transactionId, String operation) {
        List<TransactionHistory> entries = (operation == null)
                ? historyRepository.findByUserIdAndTransactionIdOrderByChangedAtDesc(userId, transactionId)
                : historyRepository.findByUserIdAndTransactionIdAndOperationOrderByChangedAtDesc(userId, transactionId, operation);

        // Parse each entry's primary snapshot once, and capture the live state (null if since deleted).
        List<Version> versions = new ArrayList<>(entries.size());
        for (TransactionHistory e : entries) {
            versions.add(versionBefore(e));
        }
        Version live = transactionRepository.findById(transactionId).map(this::liveVersion).orElse(null);

        List<TransactionHistoryDTO> result = new ArrayList<>(entries.size());
        for (int i = 0; i < entries.size(); i++) {
            TransactionHistory entry = entries.get(i);
            List<TransactionFieldChangeDTO> changes = null;
            if (HistoryOperation.UPDATE.name().equals(entry.getOperation())) {
                Version before = versions.get(i);
                Version after = afterImage(i, entries, versions, live);
                if (before != null && after != null) {
                    changes = diff(userId, before, after);
                }
            }
            result.add(toDTO(entry, changes));
        }
        return result;
    }

    /**
     * The state the transaction held immediately after the edit at {@code index}. For the most recent
     * change that is the current live transaction; otherwise it is the "before" snapshot captured by
     * the next (newer) UPDATE/DELETE. Returns null when it can't be determined unambiguously (e.g. a
     * REVERT happened next), so the diff is simply omitted rather than shown wrong.
     */
    private Version afterImage(int index, List<TransactionHistory> entries, List<Version> versions, Version live) {
        if (index == 0) {
            return live;
        }
        TransactionHistory newer = entries.get(index - 1);
        String op = newer.getOperation();
        if (HistoryOperation.UPDATE.name().equals(op) || HistoryOperation.DELETE.name().equals(op)) {
            return versions.get(index - 1);
        }
        return null;
    }

    /**
     * A transaction at one point in time.
     *
     * @param linked the other half if it was a transfer, or null
     */
    private record Version(TransactionSnapshot own, TransactionSnapshot linked) {
    }

    private Version versionBefore(TransactionHistory entry) {
        TransactionSnapshot own = primarySnapshot(entry);
        if (own == null) {
            return null;
        }
        TransactionSnapshot linked = parseSnapshots(entry.getSnapshot()).stream()
                .filter(s -> s.id().equals(own.linkedTransactionId()))
                .findFirst()
                .orElse(null);
        return new Version(own, linked);
    }

    private Version liveVersion(Transaction t) {
        TransactionSnapshot linked = t.getLinkedTransactionId() == null ? null
                : transactionRepository.findById(t.getLinkedTransactionId()).map(this::toSnapshot).orElse(null);
        return new Version(toSnapshot(t), linked);
    }

    /** The fields that differ between two versions of a transaction, formatted for display. */
    private List<TransactionFieldChangeDTO> diff(String userId, Version versionBefore, Version versionAfter) {
        TransactionSnapshot before = versionBefore.own();
        TransactionSnapshot after = versionAfter.own();
        List<TransactionFieldChangeDTO> changes = new ArrayList<>();
        addChange(changes, "Type", typeLabel(before.transactionType()), typeLabel(after.transactionType()));
        addChange(changes, "Name", before.name(), after.name());
        addChange(changes, "Amount", formatAmount(before.originalAmount()), formatAmount(after.originalAmount()));
        addChange(changes, "Currency", before.originalCurrency(), after.originalCurrency());
        addChange(changes, "Account", before.accountId(), after.accountId(), id -> accountName(userId, id));
        boolean isIncoming = Objects.equals(after.transactionType(), TransactionDbType.CREDIT.getValue());
        addChange(changes, isIncoming ? "From account" : "To account",
                accountId(versionBefore.linked()), accountId(versionAfter.linked()), id -> accountName(userId, id));
        addChange(changes, "Category", ownCategoryId(before), ownCategoryId(after), id -> categoryName(userId, id));
        addChange(changes, "Date", formatDate(before.date()), formatDate(after.date()));
        addChange(changes, "Comments", before.comments(), after.comments());
        addChange(changes, "Countable", countableLabel(before.isCountable()), countableLabel(after.isCountable()));
        return changes;
    }

    private void addChange(List<TransactionFieldChangeDTO> changes, String field, String before, String after) {
        if (!Objects.equals(before, after)) {
            changes.add(new TransactionFieldChangeDTO(field, before, after));
        }
    }

    /** Compares the ids, because two accounts that are gone have the same label. */
    private void addChange(List<TransactionFieldChangeDTO> changes, String field, Long before, Long after,
                           Function<Long, String> name) {
        if (!Objects.equals(before, after)) {
            changes.add(new TransactionFieldChangeDTO(field,
                    before == null ? null : name.apply(before), after == null ? null : name.apply(after)));
        }
    }

    private Long accountId(TransactionSnapshot snapshot) {
        return snapshot == null ? null : snapshot.accountId();
    }

    /** The category that the user chose. Transfers have an internal one. */
    private Long ownCategoryId(TransactionSnapshot snapshot) {
        return snapshot.linkedTransactionId() == null ? snapshot.categoryId() : null;
    }

    private String accountName(String userId, Long id) {
        return accountRepository.findById(id)
                .filter(account -> userId.equals(account.getUserId()))
                .map(Account::getName)
                .orElse("Deleted account");
    }

    private String categoryName(String userId, Long id) {
        return categoryRepository.findById(id)
                .filter(category -> userId.equals(category.getUserId()))
                .map(Category::getName)
                .orElse("Deleted category");
    }

    private String typeLabel(Integer value) {
        if (value == null) {
            return null;
        }
        if (value == TransactionDbType.TRANSFER_RENDERING_VALUE) {
            return "TRANSFER";
        }
        try {
            return TransactionDbType.fromValue(value).name();
        } catch (IllegalArgumentException ex) {
            return String.valueOf(value);
        }
    }

    private String formatAmount(Double amount) {
        if (amount == null) {
            return null;
        }
        if (!amount.isInfinite() && amount == Math.floor(amount)) {
            return String.valueOf(amount.longValue());
        }
        return String.valueOf(amount);
    }

    private String formatDate(Date date) {
        return date == null ? null : new SimpleDateFormat("yyyy-MM-dd").format(date);
    }

    private String countableLabel(Integer isCountable) {
        if (isCountable == null) {
            return null;
        }
        return isCountable == 0 ? "No" : "Yes";
    }

    /**
     * A page of the full change history across all of the user's transactions (most recent first),
     * optionally filtered to a single {@code operation} (e.g. {@code DELETE} for the recycle bin).
     * {@code operation} must already be a valid, canonical {@link com.trako.enums.HistoryOperation}
     * name or {@code null} for all operations. For {@code DELETE}, transactions that have been
     * restored are left out.
     */
    public TransactionHistoryPageDTO listAll(String userId, String operation, Pageable pageable) {
        Page<TransactionHistory> page;
        if (operation == null) {
            page = historyRepository.findByUserId(userId, pageable);
        } else if (HistoryOperation.DELETE.name().equals(operation)) {
            page = historyRepository.findDeleted(userId, pageable);
        } else {
            page = historyRepository.findByUserIdAndOperation(userId, operation, pageable);
        }
        return TransactionHistoryPageDTO.from(page.map(this::toDTO));
    }

    /** The recycle-bin view: every deleted transaction for the user (most recent first). */
    public List<TransactionHistoryDTO> listDeleted(String userId) {
        return historyRepository.findDeleted(userId, Pageable.unpaged(Sort.by(Sort.Direction.DESC, "changedAt", "id")))
                .stream().map(this::toDTO).collect(Collectors.toList());
    }

    private TransactionHistoryDTO toDTO(TransactionHistory entry) {
        return toDTO(entry, null);
    }

    private TransactionHistoryDTO toDTO(TransactionHistory entry, List<TransactionFieldChangeDTO> changes) {
        TransactionSnapshot primary = primarySnapshot(entry);
        Double amount = null;
        if (primary != null && primary.originalAmount() != null && primary.exchangeRate() != null) {
            amount = primary.originalAmount() * primary.exchangeRate();
        }
        return new TransactionHistoryDTO(
                entry.getId(),
                entry.getTransactionId(),
                entry.getOperation(),
                entry.getChangedAt(),
                entry.getLinkedTransactionId(),
                primary != null ? primary.name() : null,
                amount,
                primary != null ? primary.originalCurrency() : null,
                primary != null ? primary.date() : null,
                primary != null ? primary.transactionType() : null,
                changes
        );
    }

    // ==================== Revert ====================

    /**
     * Rolls back to the state captured in the given history entry: an UPDATE/DELETE of a transaction
     * (and both linked sides for a transfer) is undone. Keyed on the history id so a deleted
     * transaction — whose row no longer exists — is still addressable.
     */
    @Transactional
    public void revert(String userId, Long historyId) {
        TransactionHistory entry = historyRepository.findByIdAndUserId(historyId, userId)
                .orElseThrow(() -> new NotFoundException("History entry not found: " + historyId));

        // Flush any pending delete from earlier in this transaction and drop the first-level cache so
        // existence checks below see the true DB state.
        entityManager.flush();
        entityManager.clear();

        List<TransactionSnapshot> snapshots = parseSnapshots(entry.getSnapshot());
        if (HistoryOperation.CREATE.name().equals(entry.getOperation())) {
            List<SplitSnapshot> splits = firstSplits(userId, entry.getTransactionId());
            snapshots = snapshots.stream().map(s -> s.withSplits(splits)).collect(Collectors.toList());
        }
        for (TransactionSnapshot snapshot : snapshots) {
            applySnapshot(userId, snapshot);
        }

        // Audit the revert itself so the timeline reflects it.
        TransactionHistory audit = new TransactionHistory();
        audit.setUserId(userId);
        audit.setTransactionId(entry.getTransactionId());
        audit.setOperation(HistoryOperation.REVERT.name());
        audit.setLinkedTransactionId(entry.getLinkedTransactionId());
        audit.setChangedAt(new Date());
        audit.setSnapshot(serialize(snapshots));
        historyRepository.save(audit);
    }

    /**
     * The splits a transaction had before it was changed for the first time, or null if it never
     * was. Splits are added after the CREATE entry is recorded, so that one does not have them.
     */
    private List<SplitSnapshot> firstSplits(String userId, Long transactionId) {
        return historyRepository.findFirstByUserIdAndTransactionIdAndOperationInOrderById(userId, transactionId,
                        List.of(HistoryOperation.UPDATE.name(), HistoryOperation.DELETE.name()))
                .map(this::primarySnapshot)
                .map(TransactionSnapshot::splits)
                .orElse(null);
    }

    private void applySnapshot(String userId, TransactionSnapshot snapshot) {
        // The account must still exist and belong to the user (it may have been deleted since).
        validationService.validateAccountOwnership(userId, snapshot.accountId());

        Optional<Transaction> existing = transactionRepository.findById(snapshot.id());
        if (existing.isPresent()) {
            // Roll back an edit: overwrite the live row.
            Transaction t = existing.get();
            deleteLegFromLaterConversion(userId, t, snapshot);
            applyFields(t, snapshot);
            transactionRepository.save(t);
        } else {
            // Restore a deleted transaction, preserving its id.
            transactionRepository.insertWithId(
                    snapshot.id(),
                    snapshot.transactionType(),
                    snapshot.name(),
                    snapshot.comments(),
                    snapshot.date(),
                    snapshot.accountId(),
                    snapshot.categoryId(),
                    snapshot.isCountable(),
                    snapshot.originalCurrency(),
                    snapshot.originalAmount(),
                    snapshot.exchangeRate(),
                    snapshot.linkedTransactionId()
            );
        }
        if (snapshot.linkedTransactionId() != null) {
            // Nobody owes anything for a transfer, but older snapshots can still have splits.
            applySplits(userId, snapshot.id(), List.of());
        } else if (snapshot.splits() != null) {
            // Null if they are not known, like in snapshots from before splits were recorded.
            applySplits(userId, snapshot.id(), snapshot.splits());
        } else if (snapshot.originalAmount() != null && snapshot.exchangeRate() != null) {
            splitService.adjustToAmount(snapshot.id(), snapshot.originalAmount() * snapshot.exchangeRate());
        }
    }

    /**
     * Converting a transaction into a transfer creates a second one. If that happened after the
     * snapshot, it has to go, or the money would stay in the other account.
     */
    private void deleteLegFromLaterConversion(String userId, Transaction t, TransactionSnapshot snapshot) {
        Long legId = t.getLinkedTransactionId();
        if (legId == null || legId.equals(snapshot.linkedTransactionId())) {
            return;
        }
        transactionRepository.findById(legId)
                .filter(leg -> t.getId().equals(leg.getLinkedTransactionId()))
                .ifPresent(leg -> {
                    validationService.validateAccountOwnership(userId, leg.getAccountId());
                    transactionRepository.delete(leg);
                });
    }

    /**
     * Gives the transaction the splits of a snapshot. A current split that is the same stays as it
     * is, because it can have been settled since. Splits of deleted contacts are left out.
     */
    private void applySplits(String userId, Long transactionId, List<SplitSnapshot> snapshots) {
        List<Split> outdated = new ArrayList<>(splitRepository.findByTransactionId(transactionId));
        for (SplitSnapshot ss : snapshots) {
            Optional<Split> same = outdated.stream().filter(s -> isSameSplit(s, ss)).findFirst();
            if (same.isPresent()) {
                outdated.remove(same.get());
                continue;
            }
            if (ss.contactId() != null && contactRepository.findByIdAndUserId(ss.contactId(), userId).isEmpty()) {
                continue;
            }
            Split split = new Split();
            split.setTransactionId(transactionId);
            split.setUserId(ss.userId());
            split.setAmount(ss.amount());
            split.setContactId(ss.contactId());
            split.setSettledAt(ss.settledAt());
            split.setIsSettled(ss.isSettled());
            split.setWeight(ss.weight());
            split.setTotalWeight(ss.totalWeight());
            splitRepository.save(split);
        }
        splitRepository.deleteAll(outdated);
    }

    private boolean isSameSplit(Split split, SplitSnapshot snapshot) {
        return Objects.equals(split.getContactId(), snapshot.contactId())
                // Amounts are calculated anew on each save. The app compares them like this, too.
                && Math.abs(split.getAmount() - snapshot.amount()) < 0.005
                && Objects.equals(split.getWeight(), snapshot.weight())
                && Objects.equals(split.getTotalWeight(), snapshot.totalWeight());
    }

    private void applyFields(Transaction t, TransactionSnapshot snapshot) {
        t.setTransactionType(snapshot.transactionType() != null ? TransactionDbType.fromValue(snapshot.transactionType()) : null);
        t.setName(snapshot.name());
        t.setComments(snapshot.comments());
        t.setDate(snapshot.date());
        t.setOriginalCurrency(snapshot.originalCurrency());
        t.setOriginalAmount(snapshot.originalAmount());
        t.setExchangeRate(snapshot.exchangeRate());
        t.setAccountId(snapshot.accountId());
        t.setCategoryId(snapshot.categoryId());
        t.setIsCountable(snapshot.isCountable());
        t.setLinkedTransactionId(snapshot.linkedTransactionId());
    }

    // ==================== Serialization helpers ====================

    private String serialize(List<TransactionSnapshot> snapshots) {
        try {
            return objectMapper.writeValueAsString(snapshots);
        } catch (JsonProcessingException e) {
            throw new RuntimeException("Failed to serialize transaction snapshot", e);
        }
    }

    private List<TransactionSnapshot> parseSnapshots(String json) {
        try {
            return objectMapper.readValue(json, new TypeReference<List<TransactionSnapshot>>() {});
        } catch (JsonProcessingException e) {
            throw new RuntimeException("Failed to read transaction snapshot", e);
        }
    }

    private TransactionSnapshot primarySnapshot(TransactionHistory entry) {
        List<TransactionSnapshot> snapshots = parseSnapshots(entry.getSnapshot());
        if (snapshots.isEmpty()) {
            return null;
        }
        return snapshots.stream()
                .filter(s -> entry.getTransactionId().equals(s.id()))
                .findFirst()
                .orElse(snapshots.get(0));
    }
}
