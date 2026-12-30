package com.trako.integration.transaction;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;

import java.util.HashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests that an update saves what it was given, or refuses it.
 */
public class TransactionUpdateHttpIntegrationTest extends HttpIntegrationTestBase {

    private long cash;
    private long bank;
    private long wallet;
    private long food;

    @BeforeEach
    void createAccountsAndCategory() throws Exception {
        cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
        wallet = create("/api/accounts", Map.of("name", "Wallet", "currency", "INR"));
        food = create("/api/categories", Map.of("name", "Food", "categoryType", "EXPENSE"));
    }

    @Test
    void splitsByWeight_followTheNewAmount() throws Exception {
        long expense = create("/api/transactions", expense());
        long open = split(expense, 25, 1, 4);

        update(expense, Map.of("originalAmount", 200));
        assertThat(amountOf(open)).isEqualTo(50);

        update(expense, Map.of("exchangeRate", 2));
        assertThat(amountOf(open)).isEqualTo(100);
    }

    /**
     * The app relies on this: it saves the expense first, and then compares these splits with its own.
     */
    @Test
    void settledAndFixedSplits_stayWhenTheAmountChanges() throws Exception {
        long expense = create("/api/transactions", expense());
        long settled = split(expense, 25, 1, 4);
        assertThat(call(HttpMethod.PATCH, "/api/splits/settle/" + settled, me, null).status()).isEqualTo(200);
        long fixed = split(expense, 30, null, null);

        update(expense, Map.of("originalAmount", 200));

        assertThat(amountOf(settled)).isEqualTo(25);
        assertThat(amountOf(fixed)).isEqualTo(30);
    }

    @Test
    void aTransferUpdatedFromTheReceivingSide_getsBothAccounts() throws Exception {
        long debit = create("/api/transactions", Map.of("transactionType", 3, "accountId", cash, "toAccountId", bank,
                "originalCurrency", "INR", "originalAmount", 10, "name", "Move"));
        long credit = get("/api/transactions/" + debit).path("linkedTransactionId").asLong();

        update(credit, Map.of("transactionType", 3, "accountId", wallet, "toAccountId", bank));

        assertThat(get("/api/transactions/" + debit).path("accountId").asLong()).isEqualTo(wallet);
        assertThat(get("/api/transactions/" + credit).path("accountId").asLong()).isEqualTo(bank);
    }

    @Test
    void anExpenseThatBecomesATransferInAnotherCurrency_getsTheRateOfThatCurrency() throws Exception {
        create("/api/user-currencies", Map.of("currencyCode", "EUR", "exchangeRate", 100));
        long expense = create("/api/transactions", expense());

        update(expense, Map.of("transactionType", 3, "toAccountId", bank, "originalCurrency", "EUR"));

        JsonNode debit = get("/api/transactions/" + expense);
        // The live rate, or the stored one if that cannot be fetched
        assertThat(debit.path("exchangeRate").asDouble()).isGreaterThan(10);
        assertThat(get("/api/transactions/" + debit.path("linkedTransactionId").asLong()).path("exchangeRate"))
                .isEqualTo(debit.path("exchangeRate"));
    }

    @Test
    void anUnknownField_isRefused() throws Exception {
        long expense = create("/api/transactions", expense());

        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + expense, me, Map.of("name", "Dinner", "ammount", 1490));

        assertThat(reply.status()).isEqualTo(400);
        assertThat(reply.message()).contains("ammount");
        assertThat(get("/api/transactions/" + expense).path("name").asText()).isEqualTo("Lunch");
    }

    @Test
    void theCalculatedAmount_isRefusedWithTheFieldToUse() throws Exception {
        long expense = create("/api/transactions", expense());

        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + expense, me, Map.of("amount", 1490));

        assertThat(reply.status()).isEqualTo(400);
        assertThat(reply.message()).contains("originalAmount");
    }

    @Test
    void aTransactionSentBackAsItCame_isSavedWithItsChange() throws Exception {
        long expense = create("/api/transactions", expense());
        ObjectNode changed = get("/api/transactions/" + expense).deepCopy();
        changed.put("originalAmount", 1490);

        assertThat(call(HttpMethod.PUT, "/api/transactions/" + expense, me, changed).status()).isEqualTo(200);

        assertThat(get("/api/transactions/" + expense).path("amount").asDouble()).isEqualTo(1490);
    }

    private Map<String, Object> expense() {
        return Map.of("transactionType", 1, "accountId", cash, "categoryId", food, "originalCurrency", "INR",
                "originalAmount", 100, "name", "Lunch", "date", "2026-12-01T00:00:00.000");
    }

    private long split(long expense, double amount, Integer weight, Integer totalWeight) throws Exception {
        Map<String, Object> split = new HashMap<>(Map.of("transactionId", expense, "userId", me.id(), "amount", amount));
        split.put("weight", weight);
        split.put("totalWeight", totalWeight);
        return create("/api/splits", split);
    }

    private double amountOf(long split) throws Exception {
        return get("/api/splits/" + split).path("amount").asDouble();
    }

    private void update(long id, Map<String, Object> changes) throws Exception {
        assertThat(call(HttpMethod.PUT, "/api/transactions/" + id, me, changes).status()).isEqualTo(200);
    }
}
