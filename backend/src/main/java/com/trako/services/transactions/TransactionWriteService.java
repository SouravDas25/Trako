package com.trako.services.transactions;

import com.trako.dtos.TransferResult;
import com.trako.entities.Transaction;
import com.trako.enums.HistoryOperation;
import com.trako.enums.TransactionDbType;
import com.trako.enums.TransactionType;
import com.trako.exceptions.NotFoundException;
import com.trako.models.request.TransactionRequest;
import com.trako.repositories.TransactionRepository;
import com.trako.services.CurrencyService;
import com.trako.services.SplitService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

/**
 * Write-oriented service for {@link Transaction} mutations.
 *
 * <p>This is the single supported write-path for creating/updating/deleting transactions.
 * It acts as a facade, delegating to specific services based on transaction type.
 */
@Service
public class TransactionWriteService {

    private static final Logger logger = LoggerFactory.getLogger(TransactionWriteService.class);

    @Autowired
    private TransactionRepository transactionRepository;

    @Autowired
    private SplitService splitService;

    @Autowired
    private CurrencyService currencyService;

    @Autowired
    private TransferConversionService transferConversionService;

    @Autowired
    private TransferService transferService;

    @Autowired
    private CreditTransactionService creditTransactionService;

    @Autowired
    private DebitTransactionService debitTransactionService;

    @Autowired
    private TransactionValidationService validationService;

    @Autowired
    private TransactionHistoryService historyService;

    /**
     * Unified entry point for creating a transaction or transfer.
     * Handles all branching logic based on request data.
     *
     * @return The created Transaction (or the debit side if it's a transfer)
     */
    @Transactional
    public Transaction createUnifiedTransaction(String userId, TransactionRequest request) {
        if (request.transactionType() == null) {
            throw new IllegalArgumentException("transactionType cannot be null");
        }
        Transaction created;
        if (request.transactionType() == TransactionType.TRANSFER) {
            created = createTransfer(userId, request);
        } else {
            created = createRegularTransaction(userId, request);
        }
        historyService.record(userId, HistoryOperation.CREATE, created, List.of(created));
        return created;
    }

    private Transaction createRegularTransaction(String userId, TransactionRequest request) {
        validationService.validateCreateTransaction(request);
        if (request.transactionType() == TransactionType.CREDIT) {
            return creditTransactionService.createCreditTransaction(userId, request);
        } else {
            return debitTransactionService.createDebitTransaction(userId, request);
        }
    }

    private Transaction createTransfer(String userId, TransactionRequest request) {
        validationService.validateCreateTransfer(request);

        logger.info("Processing transfer request from account {} to account {}",
                request.getSourceAccountId(), request.toAccountId());

        Double exchangeRate = currencyService.resolveExchangeRate(userId, request.originalCurrency(), request.exchangeRate());
        validationService.validateResolvedExchangeRate(exchangeRate, request.originalCurrency());

        // Delegate to internal transfer creation
        TransferResult result = transferService.createTransfer(
                userId,
                request.getSourceAccountId(),
                request.toAccountId(),
                request.date(),
                request.originalAmount(),
                request.originalCurrency(),
                exchangeRate,
                request.name(),
                request.comments()
        );

        // Return the debit side
        return result.debit();
    }

    /**
     * Unified entry point for updating a transaction or transfer.
     * Handles all branching logic for conversions and partial updates.
     */
    @Transactional
    public Transaction updateTransaction(String userId, Long id, TransactionRequest request) {
        Transaction existing = transactionRepository.findById(id).orElseThrow(
                () -> new NotFoundException("Transaction not found")
        );
        validationService.validateAccountOwnership(userId, existing.getAccountId());

        // Snapshot the before-state (both linked sides for a transfer) so the edit can be rolled back.
        recordBeforeChange(userId, HistoryOperation.UPDATE, existing);

        boolean isExistingTransfer = existing.getLinkedTransactionId() != null;
        TransactionType requestedType = request.transactionType();

        // Null transactionType means "no type change" — resolve from existing
        if (requestedType == null) {
            if (isExistingTransfer) {
                requestedType = TransactionType.TRANSFER;
            } else {
                requestedType = TransactionType.fromValue(existing.getTransactionType().getValue());
            }
        }

        if (isExistingTransfer && requestedType == TransactionType.TRANSFER) {
            // Transfer stays a transfer
            validationService.validateUpdateTransfer(request);
            return handleTransferUpdate(userId, existing, request);
        } else if (isExistingTransfer) {
            // Transfer → Regular (DEBIT or CREDIT)
            validationService.validateConvertToTransaction(request, existing);
            validationService.validateUpdateTransaction(request);
            return transferConversionService.convertTransferToRegular(userId, id, request);
        } else if (requestedType == TransactionType.TRANSFER) {
            // Regular → Transfer
            validationService.validateConvertToTransfer(request, existing);
            return transferConversionService.convertRegularToTransfer(userId, id, request).debit();
        } else {
            // Regular stays/changes to DEBIT or CREDIT
            validationService.validateUpdateTransaction(request);
            Double amountBefore = baseAmount(existing);
            Transaction updated = requestedType == TransactionType.CREDIT
                    ? creditTransactionService.updateCreditTransaction(userId, existing, request)
                    : debitTransactionService.updateDebitTransaction(userId, existing, request);
            if (!Objects.equals(baseAmount(updated), amountBefore)) {
                splitService.adjustToAmount(updated.getId(), baseAmount(updated));
            }
            return updated;
        }
    }

    /** Calculated here, because the column is only up to date once it is read again. */
    private static Double baseAmount(Transaction transaction) {
        if (transaction.getOriginalAmount() == null || transaction.getExchangeRate() == null) return null;
        return transaction.getOriginalAmount() * transaction.getExchangeRate();
    }

    private Transaction handleTransferUpdate(String userId, Transaction existing, TransactionRequest request) {
        boolean isDebitSide = existing.getTransactionType() == TransactionDbType.DEBIT;
        boolean isCreditSide = existing.getTransactionType() == TransactionDbType.CREDIT;

        Long resolvedFromAccountId = request.fromAccountId();
        Long resolvedToAccountId = request.toAccountId();

        // Next to a destination, accountId is the source. On its own, it is the account of the side that is updated.
        if (resolvedFromAccountId == null && (isDebitSide || resolvedToAccountId != null)) {
            resolvedFromAccountId = request.accountId();
        }
        if (resolvedToAccountId == null && isCreditSide) {
            resolvedToAccountId = request.accountId();
        }

        String currency = request.originalCurrency() != null ? request.originalCurrency() : existing.getOriginalCurrency();
        Double rate = request.exchangeRate();

        if (request.originalCurrency() != null) {
            rate = currencyService.resolveExchangeRate(userId, currency, request.exchangeRate());
        } else {
            if (rate == null) {
                rate = existing.getExchangeRate();
            }
        }
        validationService.validateResolvedExchangeRate(rate, currency);

        TransferResult result = transferService.updateTransfer(
                userId,
                existing.getId(),
                resolvedFromAccountId,
                resolvedToAccountId,
                request.date(),
                request.originalAmount(),
                currency,
                rate,
                request.name(),
                request.comments()
        );

        return result.getById(existing.getId());
    }

    /**
     * Unified entry point for deleting a transaction or transfer.
     * Handles checking if it's a transfer and delegating accordingly.
     */
    @Transactional
    public void deleteUnifiedTransaction(String userId, Long id) {
        Transaction tx = transactionRepository.findById(id)
                .orElseThrow(() -> new NotFoundException("Transaction not found"));

        // Snapshot the before-state (both linked sides + splits for a transfer) before the hard delete,
        // so the transaction can be restored from the recycle bin.
        recordBeforeChange(userId, HistoryOperation.DELETE, tx);

        // We delegate to specific methods which will re-fetch and verify ownership/locking.
        if (tx.getLinkedTransactionId() != null) {
            transferService.deleteTransfer(userId, id);
        } else {
            deleteForUser(userId, id);
        }
    }

    /**
     * Records a history snapshot of {@code primary} and, when it is one side of a transfer, its linked
     * sibling — so an edit or delete can be rolled back as a single unit. Must be called before the
     * change is applied so the captured state is the pre-change state.
     */
    private void recordBeforeChange(String userId, HistoryOperation operation, Transaction primary) {
        List<Transaction> unit = new ArrayList<>();
        unit.add(primary);
        if (primary.getLinkedTransactionId() != null) {
            transactionRepository.findById(primary.getLinkedTransactionId()).ifPresent(unit::add);
        }
        historyService.record(userId, operation, primary, unit);
    }

    @Transactional
    public void deleteForUser(String userId, Long transactionId) {
        Transaction transaction = validationService.validateTransactionOwnership(userId, transactionId);
        transactionRepository.delete(transaction);
    }

    /**
     * Creates a regular transaction for the given user.
     * Retained for backward compatibility.
     *
     * @param userId  authenticated user id
     * @param request transaction request
     * @return created transaction
     */
    @Transactional
    public Transaction createTransaction(String userId, TransactionRequest request) {
        if (request.transactionType() == TransactionType.CREDIT) {
            return creditTransactionService.createCreditTransaction(userId, request);
        } else {
            return debitTransactionService.createDebitTransaction(userId, request);
        }
    }

    /**
     * Saves a transaction for the given user.
     * Retained for backward compatibility and internal use by tests.
     */
    @Transactional
    public Transaction saveForUser(String userId, Transaction transaction) {
        if (transaction.getAccountId() != null) {
            validationService.validateAccountOwnership(userId, transaction.getAccountId());
        }
        Transaction persisted = transactionRepository.saveAndFlush(transaction);
        return transactionRepository.findById(persisted.getId()).orElse(persisted);
    }
}
