package com.trako.integration.recurring;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of changes to recurring transactions. The app always sends all fields, with null for an empty one.
 */
public class RecurringUpdateHttpIntegrationTest extends HttpIntegrationTestBase {

    private static final LocalDate NEXT_YEAR = LocalDate.now().plusYears(1).withDayOfMonth(1);

    private Map<String, Object> rent;

    @BeforeEach
    void createAccountAndCategory() throws Exception {
        rent = new HashMap<>(Map.of(
                "name", "Rent",
                "transactionType", 1,
                "frequency", "MONTHLY",
                "startDate", midnight(NEXT_YEAR),
                "nextRunDate", midnight(NEXT_YEAR),
                "accountId", create("/api/accounts", Map.of("name", "Cash", "currency", "INR")),
                "categoryId", create("/api/categories", Map.of("name", "Home", "categoryType", "EXPENSE")),
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1));
        rent.put("endDate", midnight(NEXT_YEAR.plusMonths(6)));
    }

    @Test
    void anEndDateThatIsRemoved_isGone() throws Exception {
        long id = create("/api/recurring-transactions", rent);
        rent.put("endDate", null);

        assertThat(update(id, rent).path("endDate").isNull()).isTrue();
    }

    @Test
    void anEndDateThatIsNotSent_stays() throws Exception {
        long id = create("/api/recurring-transactions", rent);

        JsonNode updated = update(id, Map.of("name", "Flat"));

        assertThat(updated.path("name").asText()).isEqualTo("Flat");
        assertThat(day(updated, "endDate")).isEqualTo(NEXT_YEAR.plusMonths(6).toString());
    }

    @Test
    void aNewStartDateBeforeTheFirstRun_movesTheFirstRun() throws Exception {
        long id = create("/api/recurring-transactions", rent);
        rent.put("startDate", midnight(NEXT_YEAR.plusMonths(3)));

        JsonNode updated = update(id, rent);

        assertThat(day(updated, "startDate")).isEqualTo(NEXT_YEAR.plusMonths(3).toString());
        assertThat(day(updated, "nextRunDate")).isEqualTo(NEXT_YEAR.plusMonths(3).toString());
    }

    @Test
    void aNewStartDateAfterTheFirstRun_doesNotRepeatWhatRanAlready() throws Exception {
        rent.put("startDate", midnight(LocalDate.now()));
        rent.put("nextRunDate", midnight(LocalDate.now()));
        long id = create("/api/recurring-transactions", rent);
        String next = get("/api/recurring-transactions/" + id).path("nextRunDate").asText();

        JsonNode updated = update(id, Map.of("startDate", midnight(LocalDate.now().minusMonths(2))));

        assertThat(updated.path("nextRunDate").asText()).isEqualTo(next);
    }

    @Test
    void anotherCurrencyWithoutARate_getsTheRateOfThatCurrency() throws Exception {
        create("/api/user-currencies", Map.of("currencyCode", "EUR", "exchangeRate", 100));
        long id = create("/api/recurring-transactions", rent);

        JsonNode updated = update(id, Collections.singletonMap("originalCurrency", "EUR"));

        // The live rate, or the stored one if that cannot be fetched
        assertThat(updated.path("exchangeRate").asDouble()).isGreaterThan(10);
    }

    @Test
    void aTransferThatBecomesAnExpense_releasesItsDestination() throws Exception {
        long savings = create("/api/accounts", Map.of("name", "Savings", "currency", "INR"));
        rent.put("transactionType", 3);
        rent.put("toAccountId", savings);
        long id = create("/api/recurring-transactions", rent);
        rent.put("transactionType", 1);
        rent.put("toAccountId", null);

        assertThat(update(id, rent).path("toAccountId").isNull()).isTrue();
        assertThat(call(HttpMethod.DELETE, "/api/accounts/" + savings, me, null).status()).isEqualTo(200);
    }

    @Test
    void anExpenseWithADestination_doesNotKeepIt() throws Exception {
        rent.put("toAccountId", create("/api/accounts", Map.of("name", "Savings", "currency", "INR")));

        long id = create("/api/recurring-transactions", rent);

        assertThat(get("/api/recurring-transactions/" + id).path("toAccountId").isNull()).isTrue();
    }

    @Test
    void aTransferThatIsRenamed_keepsItsDestination() throws Exception {
        long savings = create("/api/accounts", Map.of("name", "Savings", "currency", "INR"));
        rent.put("transactionType", 3);
        rent.put("toAccountId", savings);
        long id = create("/api/recurring-transactions", rent);

        assertThat(update(id, Map.of("name", "Saving")).path("toAccountId").asLong()).isEqualTo(savings);
        assertThat(call(HttpMethod.DELETE, "/api/accounts/" + savings, me, null).status()).isNotEqualTo(200);
    }

    private JsonNode update(long id, Map<String, Object> changes) throws Exception {
        assertThat(call(HttpMethod.PUT, "/api/recurring-transactions/" + id, me, changes).status()).isEqualTo(200);
        return get("/api/recurring-transactions/" + id);
    }

    private static String midnight(LocalDate day) {
        return day + "T00:00:00.000";
    }

    private static String day(JsonNode recurring, String field) {
        return recurring.path(field).asText().substring(0, 10);
    }
}
