package com.trako.services.transactions;

import com.trako.dtos.TransferResult;
import com.trako.entities.Transaction;
import com.trako.enums.TransactionDbType;
import com.trako.enums.TransactionType;
import com.trako.exceptions.NotFoundException;
import com.trako.models.request.TransactionRequest;
import com.trako.repositories.SplitRepository;
import com.trako.repositories.TransactionRepository;
import com.trako.services.CurrencyService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

/**
 * Service for converting transactions between regular and transfer types.
 *
 * <p>Validation is performed by the caller (TransactionWriteService) before invoking these methods.
 *
 * <p>This service handles the conversion logic:
 * <ul>
 *   <li>Regular Transaction → Transfer (creates linked credit transaction, removes splits)</li>
 *   <li>Transfer → Regular Transaction (removes linked transaction)</li>
 * </ul>
 */
@Service
public class TransferConversionService {

    private static final Logger logger = LoggerFactory.getLogger(TransferConversionService.class);

    @Autowired
    private TransactionRepository transactionRepository;

    @Autowired
    private SplitRepository splitRepository;

    @Autowired
    private TransactionValidationService validationService;

    @Autowired
    private TransferService transferService;

    @Autowired
    private CurrencyService currencyService;

    @Autowired
    private CreditTransactionService creditTransactionService;

    @Autowired
    private DebitTransactionService debitTransactionService;

    /**
     * Converts a regular transaction to a transfer by:
     * 1. Updating the existing transaction to be a DEBIT with TRANSFER category
     * 2. Removing its splits
     * 3. Creating a linked CREDIT transaction in the destination account
     *
     * <p>If the request specifies a different source account (via fromAccountId or accountId),
     * the existing transaction will be moved to that account.
     *
     * @param userId        the authenticated user id
     * @param transactionId the id of the transaction to convert
     * @param request       contains toAccountId and optional field overrides (including source account)
     * @return a {@link TransferResult} containing both debit and credit transactions
     */
    @Transactional
    public TransferResult convertRegularToTransfer(String userId, Long transactionId, TransactionRequest request) {
        Long toAccountId = request.toAccountId();
        Long sourceAccountId = request.getSourceAccountId();
        
        logger.info("Converting regular transaction {} to transfer (from account {} to account {}) for user {}", 
                transactionId, sourceAccountId, toAccountId, userId);

        Transaction existing = transactionRepository.findById(transactionId)
                .orElseThrow(() -> new NotFoundException("Transaction not found: " + transactionId));

        validationService.validateAccountOwnership(userId, existing.getAccountId());
        validationService.validateAccountOwnership(userId, toAccountId);
        
        // If a different source account is specified, validate and update
        if (sourceAccountId != null && !sourceAccountId.equals(existing.getAccountId())) {
            validationService.validateAccountOwnership(userId, sourceAccountId);
            existing.setAccountId(sourceAccountId);
        }

        if (request.date() != null) existing.setDate(request.date());
        if (request.name() != null) existing.setName(request.name());
        if (request.comments() != null) existing.setComments(request.comments());
        if (request.originalAmount() != null) existing.setOriginalAmount(request.originalAmount());
        Double exchangeRate = request.exchangeRate();
        if (request.originalCurrency() != null) {
            exchangeRate = currencyService.resolveExchangeRate(userId, request.originalCurrency(), exchangeRate);
            existing.setOriginalCurrency(request.originalCurrency());
        }
        if (exchangeRate != null) existing.setExchangeRate(exchangeRate);
        validationService.validateResolvedExchangeRate(existing.getExchangeRate(), existing.getOriginalCurrency());

        Long transferCategoryId = transferService.getOrCreateTransferCategory(userId);

        existing.setCategoryId(transferCategoryId);
        existing.setTransactionType(TransactionDbType.DEBIT);
        existing.setIsCountable(0);

        // Nobody owes anything for a transfer.
        splitRepository.deleteByTransactionIdIn(List.of(transactionId));

        Transaction credit = new Transaction();
        credit.setAccountId(toAccountId);
        credit.setCategoryId(transferCategoryId);
        credit.setTransactionType(TransactionDbType.CREDIT);
        credit.setOriginalAmount(existing.getOriginalAmount());
        credit.setOriginalCurrency(existing.getOriginalCurrency());
        credit.setExchangeRate(existing.getExchangeRate());
        credit.setDate(existing.getDate());
        credit.setIsCountable(0);
        credit.setName(existing.getName());
        credit.setComments(existing.getComments());

        Transaction savedCredit = saveTransaction(userId, credit);

        existing.setLinkedTransactionId(savedCredit.getId());
        Transaction savedDebit = saveTransaction(userId, existing);

        savedCredit.setLinkedTransactionId(savedDebit.getId());
        saveTransaction(userId, savedCredit);

        return new TransferResult(savedDebit, savedCredit);
    }

    /**
     * Converts a transfer transaction back to a regular transaction by:
     * 1. Removing the linked transaction
     * 2. Updating the existing transaction like any other regular transaction
     * 3. Setting isCountable back to 1
     *
     * @param userId        the authenticated user id
     * @param transactionId the id of the transaction to convert
     * @param request       contains categoryId (required), transactionType (required), and optional fields
     * @return the updated transaction now as a regular transaction
     */
    @Transactional
    public Transaction convertTransferToRegular(String userId, Long transactionId, TransactionRequest request) {
        logger.info("Converting transfer transaction {} to regular for user {}", transactionId, userId);

        Transaction existing = transactionRepository.findById(transactionId)
                .orElseThrow(() -> new NotFoundException("Transaction not found: " + transactionId));

        validationService.validateAccountOwnership(userId, existing.getAccountId());

        Long linkedId = existing.getLinkedTransactionId();

        existing.setLinkedTransactionId(null);
        existing.setIsCountable(1); // Converting back to regular transaction

        Transaction saved = request.transactionType() == TransactionType.CREDIT
                ? creditTransactionService.updateCreditTransaction(userId, existing, request)
                : debitTransactionService.updateDebitTransaction(userId, existing, request);
        deleteTransaction(userId, linkedId);

        return saved;
    }

    private Transaction saveTransaction(String userId, Transaction transaction) {
        if (transaction.getAccountId() != null) {
            validationService.validateAccountOwnership(userId, transaction.getAccountId());
        }
        Transaction persisted = transactionRepository.saveAndFlush(transaction);
        return transactionRepository.findById(persisted.getId()).orElse(persisted);
    }

    private void deleteTransaction(String userId, Long transactionId) {
        Transaction transaction = validationService.validateTransactionOwnership(userId, transactionId);
        transactionRepository.delete(transaction);
    }
}
