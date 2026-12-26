package com.trako.integration.transaction;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of the change history, the recycle bin and what a reset leaves of them.
 */
public class TransactionHistoryHttpIntegrationTest extends HttpIntegrationTestBase {

    private long cash;
    private long bank;
    private long savings;
    private long food;
    private long travel;

    @BeforeEach
    void createAccountsAndCategories() throws Exception {
        cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
        savings = create("/api/accounts", Map.of("name", "Savings", "currency", "INR"));
        food = create("/api/categories", Map.of("name", "Food", "categoryType", "EXPENSE"));
        travel = create("/api/categories", Map.of("name", "Travel", "categoryType", "EXPENSE"));
    }

    // ------------------------------------------------------------------ reset

    /**
     * The app promises that either of them deletes ALL transactions, and that it cannot be undone.
     */
    @ParameterizedTest
    @ValueSource(strings = {"/api/user/data", "/api/user/transactions"})
    void aReset_leavesNothingToReadOrToRestore(String reset) throws Exception {
        long lunch = create("/api/transactions", expense("Lunch"));
        update(lunch, Map.of("originalAmount", 200));
        delete(lunch);
        create("/api/transactions", expense("Dinner"));

        assertThat(call(HttpMethod.DELETE, reset, me, null).status()).isEqualTo(200);

        assertThat(get("/api/transactions/history").path("history")).isEmpty();
        assertThat(get("/api/transactions/trash")).isEmpty();
        assertThat(get("/api/transactions/" + lunch + "/history")).isEmpty();
    }

    @Test
    void resettingAllData_deletesStoredSettings() throws Exception {
        create("/api/json-store", Map.of("name", "LAST_READ_SMS_ID", "value", "42"));
        assertThat(get("/api/json-store")).hasSize(1);

        assertThat(call(HttpMethod.DELETE, "/api/user/data", me, null).status()).isEqualTo(200);

        assertThat(get("/api/json-store")).isEmpty();
    }

    @ParameterizedTest
    @ValueSource(strings = {"/api/user/data", "/api/user/transactions"})
    void aReset_leavesOtherUsersAlone(String reset) throws Exception {
        delete(create("/api/transactions", expense("Lunch")));
        create("/api/json-store", Map.of("name", "LAST_READ_SMS_ID", "value", "42"));

        assertThat(call(HttpMethod.DELETE, reset, createPerson(), null).status()).isEqualTo(200);

        assertThat(get("/api/transactions/history").path("history")).hasSize(2);
        assertThat(get("/api/transactions/trash")).hasSize(1);
        assertThat(get("/api/json-store")).hasSize(1);
    }

    // ------------------------------------------------------------ recycle bin

    @Test
    void aRestoredTransaction_isNoLongerInTheRecycleBin() throws Exception {
        long lunch = create("/api/transactions", expense("Lunch"));
        long dinner = create("/api/transactions", expense("Dinner"));
        delete(lunch);
        delete(dinner);
        assertThat(deleted()).containsExactly("Dinner", "Lunch");

        restore(lunch);
        assertThat(deleted()).containsExactly("Dinner");
        // What happened is still in the history.
        assertThat(operations(lunch)).containsExactly("REVERT", "DELETE", "CREATE");

        // Deleted once more, it is there once, and comes back as it was last.
        update(lunch, Map.of("name", "Late lunch"));
        delete(lunch);
        assertThat(deleted()).containsExactly("Late lunch", "Dinner");
        restore(lunch);
        assertThat(get("/api/transactions/" + lunch).path("name").asText()).isEqualTo("Late lunch");
        assertThat(deleted()).containsExactly("Dinner");
    }

    /**
     * Either half can be deleted, and takes the other one with it.
     */
    @Test
    void aTransfer_isInTheRecycleBinOnce_whicheverHalfWasDeleted() throws Exception {
        long outgoing = create("/api/transactions", transfer(cash, bank));
        long incoming = get("/api/transactions/" + outgoing).path("linkedTransactionId").asLong();
        delete(outgoing);
        restore(outgoing);
        assertThat(deleted()).isEmpty();

        delete(incoming);
        assertThat(deleted()).containsExactly("Moved");
        restore(incoming);
        assertThat(deleted()).isEmpty();
        assertThat(get("/api/transactions/" + outgoing).path("linkedTransactionId").asLong()).isEqualTo(incoming);
    }

    // ---------------------------------------------------------------- changes

    @Test
    void theHistory_namesAChangedAccountAndCategory() throws Exception {
        long lunch = create("/api/transactions", expense("Lunch"));
        update(lunch, Map.of("accountId", bank, "categoryId", travel, "originalAmount", 200));

        assertThat(latestChanges(lunch)).isEqualTo(Map.of(
                "Amount", "100 > 200", "Account", "Cash > Bank", "Category", "Food > Travel"));
    }

    @Test
    void theHistory_namesBothAccountsOfATransfer() throws Exception {
        long outgoing = create("/api/transactions", transfer(cash, bank));
        long incoming = get("/api/transactions/" + outgoing).path("linkedTransactionId").asLong();

        update(outgoing, Map.of("transactionType", 3, "fromAccountId", cash, "toAccountId", savings));
        assertThat(latestChanges(outgoing)).isEqualTo(Map.of("To account", "Bank > Savings"));

        update(outgoing, Map.of("transactionType", 3, "fromAccountId", bank, "toAccountId", savings));
        assertThat(latestChanges(outgoing)).isEqualTo(Map.of("Account", "Cash > Bank"));

        update(incoming, Map.of("transactionType", 3, "fromAccountId", cash, "toAccountId", savings));
        assertThat(latestChanges(incoming)).isEqualTo(Map.of("From account", "Bank > Cash"));
    }

    /**
     * The category of a transfer is an internal one, so it is not named.
     */
    @Test
    void theHistory_showsWhereTheMoneyOfANewTransferWent() throws Exception {
        long lunch = create("/api/transactions", expense("Lunch"));
        update(lunch, Map.of("transactionType", 3, "toAccountId", bank));

        assertThat(latestChanges(lunch))
                .containsEntry("Category", "Food > null")
                .containsEntry("To account", "null > Bank")
                .doesNotContainKey("Account");
    }

    @Test
    void theHistory_saysIfAnAccountIsGone() throws Exception {
        long lunch = create("/api/transactions", expense("Lunch"));
        update(lunch, Map.of("accountId", bank));
        assertThat(call(HttpMethod.DELETE, "/api/accounts/" + cash, me, null).status()).isEqualTo(200);

        assertThat(latestChanges(lunch)).isEqualTo(Map.of("Account", "Deleted account > Bank"));
    }

    // ------------------------------------------------------------------ links

    /**
     * Only the backend links transactions, when it creates the two halves of a transfer.
     */
    @ParameterizedTest
    @ValueSource(ints = {1, 2})
    void aLinkInTheRequest_isIgnored(int type) throws Exception {
        long salary = create("/api/transactions", expense("Salary"));
        Person somebodyElse = me;
        me = createPerson();
        createAccountsAndCategories();
        long rent = create("/api/transactions", expense("Rent"));

        for (long other : List.of(rent, salary)) {
            Map<String, Object> request = new HashMap<>(expense("Lunch"));
            request.put("transactionType", type);
            request.put("linkedTransactionId", other);
            long lunch = create("/api/transactions", request);

            assertThat(get("/api/transactions/" + lunch).path("linkedTransactionId").isNull()).isTrue();
            update(lunch, Map.of("originalAmount", 200));
            delete(lunch);
        }

        assertThat(get("/api/transactions/" + rent).path("name").asText()).isEqualTo("Rent");
        me = somebodyElse;
        assertThat(get("/api/transactions/" + salary).path("name").asText()).isEqualTo("Salary");
    }

    // ---------------------------------------------------------------- helpers

    private Map<String, Object> expense(String name) {
        return Map.of(
                "transactionType", 1,
                "name", name,
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", cash,
                "categoryId", food,
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1);
    }

    private Map<String, Object> transfer(long from, long to) {
        return Map.of(
                "transactionType", 3,
                "name", "Moved",
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", from,
                "toAccountId", to,
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1);
    }

    private void update(long id, Map<String, Object> changes) throws Exception {
        assertThat(call(HttpMethod.PUT, "/api/transactions/" + id, me, changes).status()).isEqualTo(200);
    }

    private void delete(long id) throws Exception {
        assertThat(call(HttpMethod.DELETE, "/api/transactions/" + id, me, null).status()).isEqualTo(200);
    }

    private void restore(long id) throws Exception {
        long entry = get("/api/transactions/" + id + "/history?operation=DELETE").get(0).path("id").asLong();
        assertThat(call(HttpMethod.POST, "/api/transactions/history/" + entry + "/revert", me, null).status())
                .isEqualTo(200);
    }

    /**
     * The names in the recycle bin, newest first. The app and the CLI ask for it in different ways.
     */
    private List<String> deleted() throws Exception {
        JsonNode page = get("/api/transactions/history?operation=DELETE");
        List<String> names = new ArrayList<>(page.path("history").findValuesAsText("name"));
        assertThat(page.path("totalElements").asInt()).isEqualTo(names.size());
        assertThat(get("/api/transactions/trash").findValuesAsText("name")).isEqualTo(names);
        return names;
    }

    private List<String> operations(long id) throws Exception {
        return get("/api/transactions/" + id + "/history").findValuesAsText("operation");
    }

    /**
     * What the last edit changed, as "before > after" by field.
     */
    private Map<String, String> latestChanges(long id) throws Exception {
        Map<String, String> changes = new HashMap<>();
        for (JsonNode change : get("/api/transactions/" + id + "/history?operation=UPDATE").get(0).path("changes")) {
            changes.put(change.path("field").asText(),
                    change.path("before").asText() + " > " + change.path("after").asText());
        }
        return changes;
    }
}
