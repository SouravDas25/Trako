package com.trako.integration.recurring;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.HashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of recurring transfers. The user does not choose a category for them.
 */
public class RecurringTransferHttpIntegrationTest extends HttpIntegrationTestBase {

    private long cash;
    private long bank;
    private long food;

    @BeforeEach
    void createAccountsAndCategory() throws Exception {
        cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
        food = create("/api/categories", Map.of("name", "Food", "categoryType", "EXPENSE"));
    }

    /**
     * @param categoryId the app sends 0 for a transfer
     */
    @ParameterizedTest
    @NullSource
    @ValueSource(longs = {0})
    void aTransferWithoutACategory_isSavedAndMovesMoney(Long categoryId) throws Exception {
        long id = create("/api/recurring-transactions", recurring(3, categoryId));

        assertThat(categoryOf(id)).isEqualTo("TRANSFER");
        JsonNode moved = transactions();
        assertThat(moved).hasSize(1);
        assertThat(moved.get(0).path("accountId").asLong()).isEqualTo(cash);
        long incoming = moved.get(0).path("linkedTransactionId").asLong();
        assertThat(get("/api/transactions/" + incoming).path("accountId").asLong()).isEqualTo(bank);
    }

    @Test
    void anExpenseThatBecomesATransfer_getsTheCategoryForTransfers() throws Exception {
        long id = create("/api/recurring-transactions", recurring(1, food));

        assertThat(call(HttpMethod.PUT, "/api/recurring-transactions/" + id, me, recurring(3, 0L)).status())
                .isEqualTo(200);

        assertThat(categoryOf(id)).isEqualTo("TRANSFER");
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(longs = {0})
    void anExpenseWithoutACategory_isRefused(Long categoryId) throws Exception {
        assertThat(call(HttpMethod.POST, "/api/recurring-transactions", me, recurring(1, categoryId)).status())
                .isEqualTo(400);
        assertThat(get("/api/recurring-transactions")).isEmpty();
    }

    private Map<String, Object> recurring(int type, Long categoryId) {
        Map<String, Object> request = new HashMap<>(Map.of(
                "name", "Savings",
                "transactionType", type,
                "frequency", "MONTHLY",
                "startDate", LocalDate.now() + "T00:00:00.000",
                "nextRunDate", LocalDate.now() + "T00:00:00.000",
                "accountId", cash,
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1));
        request.put("categoryId", categoryId);
        if (type == 3) {
            request.put("toAccountId", bank);
        }
        return request;
    }

    private String categoryOf(long id) throws Exception {
        long categoryId = get("/api/recurring-transactions/" + id).path("categoryId").asLong();
        return get("/api/categories/" + categoryId).path("name").asText();
    }

    private JsonNode transactions() throws Exception {
        LocalDate today = LocalDate.now();
        return get("/api/transactions?month=" + today.getMonthValue() + "&year=" + today.getYear()).path("transactions");
    }
}
