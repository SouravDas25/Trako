package com.trako.integration.transaction;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of searching for transfers, which are stored as two transactions each.
 */
public class TransferSearchHttpIntegrationTest extends HttpIntegrationTestBase {

    private static final int TRANSFER = 3;

    private long cash;
    private long bank;

    @BeforeEach
    void createAccounts() throws Exception {
        cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
    }

    @Test
    void aTransfer_isFoundOnce_asATransferFromItsFirstAccount() throws Exception {
        long id = createTransfer("Savings");

        JsonNode found = search("query=savings");
        assertThat(found.path("totalResults").asInt()).isEqualTo(1);
        assertHits(found, id);
        JsonNode transaction = found.path("results").get(0).path("transaction");
        assertThat(transaction.path("transactionType").asInt()).isEqualTo(TRANSFER);
        assertThat(transaction.path("account").path("name").asText()).isEqualTo("Cash");
    }

    @Test
    void aTransfer_isFoundOnceInEachOfItsAccounts() throws Exception {
        long outgoing = createTransfer("Savings");
        long incoming = get("/api/transactions/" + outgoing).path("linkedTransactionId").asLong();

        assertHits(search("query=savings&accountIds=" + cash), outgoing);
        assertHits(search("query=savings&accountIds=" + cash + "," + bank), outgoing);

        JsonNode inBank = search("query=savings&accountIds=" + bank);
        assertHits(inBank, incoming);
        assertThat(inBank.path("results").get(0).path("transaction").path("transactionType").asInt())
                .isEqualTo(TRANSFER);
    }

    /**
     * Without a name, the two transactions are called "Transfer Out" and "Transfer In".
     */
    @ParameterizedTest
    @CsvSource({"transfer, Cash", "transfer out, Cash", "transfer in, Bank"})
    void aTransferWithoutAName_isFoundOnceByEitherOfItsNames(String query, String account) throws Exception {
        createTransfer(null);

        JsonNode found = search("query=" + query);
        assertThat(found.path("totalResults").asInt()).isEqualTo(1);
        assertThat(found.path("results")).hasSize(1);
        assertThat(found.path("results").get(0).path("transaction").path("account").path("name").asText())
                .isEqualTo(account);
    }

    @Test
    void thePages_countEachTransferOnce() throws Exception {
        List<Long> newestFirst = new ArrayList<>();
        for (int i = 0; i < 3; i++) {
            newestFirst.add(0, createTransfer("Savings"));
        }

        JsonNode first = search("query=savings&size=2&page=0");
        assertHits(first, newestFirst.get(0), newestFirst.get(1));
        assertThat(first.path("totalResults").asInt()).isEqualTo(3);
        assertThat(first.path("totalPages").asInt()).isEqualTo(2);
        assertThat(first.path("hasNext").asBoolean()).isTrue();

        JsonNode second = search("query=savings&size=2&page=1");
        assertHits(second, newestFirst.get(2));
        assertThat(second.path("hasNext").asBoolean()).isFalse();
    }

    @Test
    void anExpenseAndAnIncome_areStillFoundAsWhatTheyAre() throws Exception {
        long category = create("/api/categories",
                Map.of("name", "Food " + UUID.randomUUID(), "categoryType", "EXPENSE"));
        for (int type : new int[]{1, 2}) {
            long id = create("/api/transactions", transaction(type, "Type " + type, Map.of("categoryId", category)));

            JsonNode found = search("query=type " + type);
            assertHits(found, id);
            assertThat(found.path("results").get(0).path("transaction").path("transactionType").asInt())
                    .isEqualTo(type);
        }
    }

    private JsonNode search(String query) throws Exception {
        return get("/api/transactions/search?" + query);
    }

    private static void assertHits(JsonNode found, Long... ids) {
        List<Long> foundIds = new ArrayList<>();
        found.path("results").forEach(hit -> foundIds.add(hit.path("transaction").path("id").asLong()));
        assertThat(foundIds).containsExactly(ids);
    }

    /**
     * @return the outgoing one of its two transactions
     */
    private long createTransfer(String name) throws Exception {
        return create("/api/transactions", transaction(TRANSFER, name, Map.of("toAccountId", bank)));
    }

    private Map<String, Object> transaction(int type, String name, Map<String, Object> more) {
        Map<String, Object> request = new HashMap<>(more);
        request.put("transactionType", type);
        request.put("name", name);
        request.put("date", LocalDate.now() + "T12:00:00.000");
        request.put("accountId", cash);
        request.put("originalCurrency", "INR");
        request.put("originalAmount", 100);
        request.put("exchangeRate", 1);
        return request;
    }
}
