package com.trako.models.request;

import com.fasterxml.jackson.annotation.JsonAnySetter;
import com.trako.enums.TransactionType;
import com.trako.exceptions.BadRequestException;

import java.util.Date;
import java.util.Set;

/**
 * Unified request model for creating transactions and transfers.
 *
 * <p>For regular transactions: Include accountId, categoryId, transactionType, originalAmount, originalCurrency, etc.
 * <p>For transfers: Set transactionType to TRANSFER, include accountId (or fromAccountId), toAccountId, originalAmount, and originalCurrency.
 * transactionType=TRANSFER is the signal that this is a transfer request; toAccountId is required in that case.
 */
public record TransactionRequest(
        // Common fields
        Long id,
        Long accountId,  // For transactions, this is the account. For transfers, this is the source (fromAccountId)
        Date date,
        String name,
        String comments,

        // Regular transaction fields
        Long categoryId,
        TransactionType transactionType,  // 1=DEBIT, 2=CREDIT
        String originalCurrency,
        Double originalAmount,
        Double exchangeRate,
        Long linkedTransactionId,  // Ignored: only the backend links the two halves of a transfer

        // Transfer-specific field
        Long toAccountId,  // Required when transactionType=TRANSFER
        Long fromAccountId  // Alternative to accountId for transfers (for API clarity)
) {

    /**
     * Calculated by the backend. Whoever sends back a transaction as they got it includes them.
     */
    private static final Set<String> CALCULATED = Set.of("transfer", "sourceAccountId", "isCountable");

    /**
     * Refuses a field that does not exist, such as a misspelled one. It would otherwise look as if it was saved.
     */
    @JsonAnySetter
    void refuseUnknown(String field, Object value) {
        if (value == null || CALCULATED.contains(field)) {
            return;
        }
        if (field.equals("amount")) {
            // Next to the amount that counts, it is only what the client got before.
            if (originalAmount != null) return;
            throw new BadRequestException("amount is calculated. Use originalAmount to change it");
        }
        throw new BadRequestException("Unknown field: " + field);
    }

    /**
     * Checks if this request represents a transfer (vs a regular transaction).
     * transactionType=TRANSFER is the canonical signal; toAccountId is required when this is true.
     */
    public boolean isTransfer() {
        return transactionType == TransactionType.TRANSFER;
    }

    /**
     * Gets the source account ID for transfers (supports both accountId and fromAccountId).
     */
    public Long getSourceAccountId() {
        if (fromAccountId != null) {
            return fromAccountId;
        }
        return accountId;
    }
}
