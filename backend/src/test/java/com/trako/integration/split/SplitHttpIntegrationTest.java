package com.trako.integration.split;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.entities.TransactionHistory;
import com.trako.integration.HttpIntegrationTestBase;
import com.trako.repositories.TransactionHistoryRepository;
import liquibase.Scope;
import liquibase.changelog.FastCheckService;
import liquibase.integration.spring.SpringLiquibase;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpMethod;
import org.springframework.jdbc.core.JdbcTemplate;

import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of splits.
 */
public class SplitHttpIntegrationTest extends HttpIntegrationTestBase {

    /**
     * The key in {@link #splitsByContact()} of a split without a contact.
     */
    private static final long NO_CONTACT = 0;

    /**
     * For making an entry look like one from an older version.
     */
    @Autowired
    private TransactionHistoryRepository historyRepository;

    /**
     * For updating the database again, like a new version of the backend does when it starts.
     */
    @Autowired
    private SpringLiquibase liquibase;

    @Autowired
    private JdbcTemplate database;

    private long accountId;
    private long categoryId;
    private long asha;
    private long bina;
    /**
     * An expense of 1200.
     */
    private long dinner;

    @BeforeEach
    void createExpense() throws Exception {
        accountId = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        categoryId = create("/api/categories", Map.of("name", "Food " + UUID.randomUUID(), "categoryType", "EXPENSE"));
        asha = create("/api/contacts", Map.of("name", "Asha", "phoneNo", "9000000001"));
        bina = create("/api/contacts", Map.of("name", "Bina", "phoneNo", "9000000002"));
        dinner = create("/api/transactions", expense("Dinner", 1200));
    }

    // ---------------------------------------------------------------- reading

    @Test
    void weights_areReturnedByEveryEndpointThatListsSplits() throws Exception {
        long id = createSplit(asha, 300, 1.5, 6.0);

        assertSplit(get("/api/splits/" + id), id, 300, 1.5, 6.0);
        for (String path : List.of(
                "/api/splits",
                "/api/splits/unsettled",
                "/api/splits/transaction/" + dinner,
                "/api/splits/contact/" + asha,
                "/api/splits/contact/" + asha + "/unsettled")) {
            JsonNode splits = get(path);
            assertThat(splits).as(path).hasSize(1);
            assertSplit(splits.get(0), id, 300, 1.5, 6.0);
        }
        assertThat(get("/api/splits/contact/" + bina)).isEmpty();
    }

    @Test
    void typedAmount_hasNoWeights() throws Exception {
        long id = createSplit(asha, 450.50, null, null);

        assertSplit(get("/api/splits/" + id), id, 450.50, null, null);
    }

    /**
     * The app's Home and account pages load their lists like this.
     */
    @Test
    void expandedTransactionLists_carryTheSplitsAndTheirContacts() throws Exception {
        long first = createSplit(asha, 300, 1.0, 4.0);
        long second = createSplit(bina, 450.50, null, null);
        LocalDate today = LocalDate.now();
        String query = "?expand=true&month=" + today.getMonthValue() + "&year=" + today.getYear();

        for (String path : List.of(
                "/api/transactions" + query,
                "/api/accounts/" + accountId + "/transactions" + query)) {
            JsonNode transactions = get(path).path("transactions");
            assertThat(transactions).as(path).hasSize(1);
            JsonNode splits = transactions.get(0).path("splits");
            assertThat(splits).as(path).hasSize(2);

            Map<Long, JsonNode> byId = new HashMap<>();
            splits.forEach(row -> byId.put(row.path("split").path("id").asLong(), row));
            assertSplit(byId.get(first).path("split"), first, 300, 1.0, 4.0);
            assertThat(byId.get(first).path("contact").path("name").asText()).isEqualTo("Asha");
            assertSplit(byId.get(second).path("split"), second, 450.50, null, null);
            assertThat(byId.get(second).path("contact").path("name").asText()).isEqualTo("Bina");
        }
    }

    // --------------------------------------------------------------- changing

    @Test
    void settlingAndUnsettling_keepsTheAmountAndTheWeights() throws Exception {
        long id = createSplit(asha, 300, 1.0, 4.0);
        createSplit(bina, 300, 1.0, 4.0);

        assertThat(call(HttpMethod.PATCH, "/api/splits/settle/" + id, me, null).status()).isEqualTo(200);
        JsonNode settled = get("/api/splits/" + id);
        assertSplit(settled, id, 300, 1.0, 4.0);
        assertThat(settled.path("isSettled").asInt()).isEqualTo(1);
        assertThat(settled.path("settledAt").isNull()).isFalse();
        assertThat(get("/api/splits/contact/" + asha + "/unsettled")).isEmpty();
        assertThat(get("/api/splits/unsettled")).hasSize(1);

        assertThat(call(HttpMethod.PATCH, "/api/splits/unsettle/" + id, me, null).status()).isEqualTo(200);
        JsonNode unsettled = get("/api/splits/" + id);
        assertSplit(unsettled, id, 300, 1.0, 4.0);
        assertThat(unsettled.path("isSettled").asInt()).isZero();
        assertThat(unsettled.path("settledAt").isNull()).isTrue();
        assertThat(get("/api/splits/unsettled")).hasSize(2);
    }

    /**
     * The app's "Settle" button is for all splits of a contact, also those that were paid before.
     */
    @Test
    void settlingAPaidSplitAgain_keepsTheDateOfThePayment() throws Exception {
        Map<String, Object> paid = split(dinner, asha, 300.0, null, null);
        paid.put("isSettled", 1);
        paid.put("settledAt", "2026-01-05T10:00:00.000Z");
        long id = create("/api/splits", paid);
        String paidAt = get("/api/splits/" + id).path("settledAt").asText();
        assertThat(paidAt).startsWith("2026-01-05");

        assertThat(call(HttpMethod.PATCH, "/api/splits/settle/" + id, me, null).status()).isEqualTo(200);
        JsonNode settled = get("/api/splits/" + id);
        assertThat(settled.path("isSettled").asInt()).isEqualTo(1);
        assertThat(settled.path("settledAt").asText()).isEqualTo(paidAt);

        // A payment that was taken back does not count any more.
        assertThat(call(HttpMethod.PATCH, "/api/splits/unsettle/" + id, me, null).status()).isEqualTo(200);
        assertThat(call(HttpMethod.PATCH, "/api/splits/settle/" + id, me, null).status()).isEqualTo(200);
        assertThat(get("/api/splits/" + id).path("settledAt").asText()).isGreaterThan(paidAt);
    }

    /**
     * The app changes a split by deleting it and creating a new one.
     */
    @Test
    void replacingASplit_leavesTheOthersAlone() throws Exception {
        long kept = createSplit(asha, 300, 1.0, 4.0);
        long replaced = createSplit(bina, 300, 1.0, 4.0);
        call(HttpMethod.PATCH, "/api/splits/settle/" + kept, me, null);

        assertThat(call(HttpMethod.DELETE, "/api/splits/" + replaced, me, null).status()).isEqualTo(200);
        long created = createSplit(bina, 450.50, null, null);

        assertThat(call(HttpMethod.GET, "/api/splits/" + replaced, me, null).status()).isEqualTo(404);
        assertThat(get("/api/splits/transaction/" + dinner)).hasSize(2);
        assertSplit(get("/api/splits/" + created), created, 450.50, null, null);
        JsonNode settled = get("/api/splits/" + kept);
        assertSplit(settled, kept, 300, 1.0, 4.0);
        assertThat(settled.path("isSettled").asInt()).isEqualTo(1);
    }

    @Test
    void editingTheTransaction_adjustsSplitsByWeight_andLeavesFixedOnesAlone() throws Exception {
        long byWeight = createSplit(asha, 300, 1.0, 4.0);
        long fixed = createSplit(bina, 450.50, null, null);

        Reply edited = call(HttpMethod.PUT, "/api/transactions/" + dinner, me, expense("Late dinner", 2000));
        assertThat(edited.status()).isEqualTo(200);

        assertThat(get("/api/transactions/" + dinner).path("amount").asDouble()).isEqualTo(2000);
        assertThat(get("/api/splits/transaction/" + dinner)).hasSize(2);
        assertSplit(get("/api/splits/" + byWeight), byWeight, 500, 1.0, 4.0);
        assertSplit(get("/api/splits/" + fixed), fixed, 450.50, null, null);
    }

    @Test
    void deletingTheTransaction_deletesItsSplits_andRestoringItBringsThemBack() throws Exception {
        long byWeight = createSplit(asha, 300, 1.0, 4.0);
        createSplit(bina, 450.50, null, null);
        call(HttpMethod.PATCH, "/api/splits/settle/" + byWeight, me, null);

        assertThat(call(HttpMethod.DELETE, "/api/transactions/" + dinner, me, null).status()).isEqualTo(200);
        assertThat(get("/api/splits")).isEmpty();

        long historyId = get("/api/transactions/trash").get(0).path("id").asLong();
        assertThat(call(HttpMethod.POST, "/api/transactions/history/" + historyId + "/revert", me, null).status())
                .isEqualTo(200);

        JsonNode restored = get("/api/splits/transaction/" + dinner);
        assertThat(restored).hasSize(2);
        Map<Long, JsonNode> byContact = new HashMap<>();
        restored.forEach(split -> byContact.put(split.path("contactId").asLong(), split));
        JsonNode ashas = byContact.get(asha);
        assertSplit(ashas, ashas.path("id").asLong(), 300, 1.0, 4.0);
        assertThat(ashas.path("isSettled").asInt()).isEqualTo(1);
        JsonNode binas = byContact.get(bina);
        assertSplit(binas, binas.path("id").asLong(), 450.50, null, null);
        assertThat(binas.path("isSettled").asInt()).isZero();
    }

    @Test
    void undoingAnEdit_bringsTheSplitsBack() throws Exception {
        long ashas = createSplit(asha, 300, 1.0, 4.0);
        long binas = createSplit(bina, 450.50, null, null);
        call(HttpMethod.PATCH, "/api/splits/settle/" + ashas, me, null);
        editDinner("Late dinner", 2000);
        deleteSplit(ashas);
        deleteSplit(binas);
        createSplit(asha, 1000, 1.0, 2.0);

        revertLatest("UPDATE");

        assertThat(get("/api/transactions/" + dinner).path("amount").asDouble()).isEqualTo(1200);
        Map<Long, JsonNode> splits = splitsByContact();
        assertThat(splits).containsOnlyKeys(asha, bina);
        assertSplit(splits.get(asha), splits.get(asha).path("id").asLong(), 300, 1.0, 4.0);
        assertThat(splits.get(asha).path("isSettled").asInt()).isEqualTo(1);
        assertSplit(splits.get(bina), splits.get(bina).path("id").asLong(), 450.50, null, null);
        assertThat(splits.get(bina).path("isSettled").asInt()).isZero();
    }

    @Test
    void undoingAnEdit_keepsAPaymentThatWasRecordedSince() throws Exception {
        long ashas = createSplit(asha, 300, 1.0, 4.0);
        long binas = createSplit(bina, 300, 1.0, 4.0);
        editDinner("Late dinner", 1200);
        deleteSplit(binas);
        createSplit(bina, 450.50, null, null);
        call(HttpMethod.PATCH, "/api/splits/settle/" + ashas, me, null);

        revertLatest("UPDATE");

        Map<Long, JsonNode> splits = splitsByContact();
        assertThat(splits).containsOnlyKeys(asha, bina);
        assertSplit(splits.get(asha), ashas, 300, 1.0, 4.0);
        assertThat(splits.get(asha).path("isSettled").asInt()).isEqualTo(1);
        assertSplit(splits.get(bina), splits.get(bina).path("id").asLong(), 300, 1.0, 4.0);
    }

    @Test
    void undoingAnEdit_leavesOutTheSplitsOfDeletedContacts() throws Exception {
        long ashas = createSplit(asha, 300, 1.0, 4.0);
        long binas = createSplit(bina, 300, 1.0, 4.0);
        editDinner("Late dinner", 2000);
        deleteSplit(ashas);
        deleteSplit(binas);
        createSplit(bina, 1000, 1.0, 2.0);
        assertThat(call(HttpMethod.DELETE, "/api/contacts/" + asha, me, null).status()).isEqualTo(200);

        revertLatest("UPDATE");

        Map<Long, JsonNode> splits = splitsByContact();
        assertThat(splits).containsOnlyKeys(bina);
        assertSplit(splits.get(bina), splits.get(bina).path("id").asLong(), 300, 1.0, 4.0);
    }

    @Test
    void undoingAnEdit_adjustsTheSplitsIfTheHistoryDoesNotHaveThem() throws Exception {
        long id = createSplit(asha, 300, 1.0, 4.0);
        editDinner("Late dinner", 2000);
        TransactionHistory entry = historyRepository
                .findByUserIdAndTransactionIdAndOperationOrderByChangedAtDesc(me.id(), dinner, "UPDATE").get(0);
        String withoutSplits = entry.getSnapshot().replaceAll("\"splits\":\\[.*?]", "\"splits\":null");
        assertThat(withoutSplits).isNotEqualTo(entry.getSnapshot());
        entry.setSnapshot(withoutSplits);
        historyRepository.save(entry);

        revertLatest("UPDATE");

        assertThat(get("/api/transactions/" + dinner).path("amount").asDouble()).isEqualTo(1200);
        assertThat(splitsByContact()).containsOnlyKeys(asha);
        assertSplit(get("/api/splits/" + id), id, 300, 1.0, 4.0);
    }

    /**
     * The history entry of the creation is older than the splits, so it does not have them.
     */
    @Test
    void goingBackToTheCreation_keepsTheSplitsOfATransactionThatWasNotEdited() throws Exception {
        long id = createSplit(asha, 300, 1.0, 4.0);

        revertLatest("CREATE");

        assertThat(splitsByContact()).containsOnlyKeys(asha);
        assertSplit(get("/api/splits/" + id), id, 300, 1.0, 4.0);
    }

    @Test
    void goingBackToTheCreation_bringsBackTheSplitsFromBeforeTheFirstEdit() throws Exception {
        long first = createSplit(asha, 300, 1.0, 4.0);
        editDinner("Late dinner", 2000);
        deleteSplit(first);
        long second = createSplit(bina, 1000, 1.0, 2.0);
        editDinner("Early dinner", 3000);
        deleteSplit(second);
        createSplit(bina, 1500, 1.0, 2.0);

        // The second time, there is an entry of the first time in between.
        for (int i = 0; i < 2; i++) {
            revertLatest("CREATE");

            assertThat(get("/api/transactions/" + dinner).path("amount").asDouble()).isEqualTo(1200);
            Map<Long, JsonNode> splits = splitsByContact();
            assertThat(splits).containsOnlyKeys(asha);
            assertSplit(splits.get(asha), splits.get(asha).path("id").asLong(), 300, 1.0, 4.0);
        }

        // And the entry that this left behind can be reverted to as well.
        revertLatest("REVERT");
        assertThat(splitsByContact()).containsOnlyKeys(asha);
    }

    @Test
    void restoringATransaction_leavesOutTheSplitsOfDeletedContacts() throws Exception {
        createSplit(asha, 300, 1.0, 4.0);
        long binas = createSplit(bina, 450.50, null, null);
        call(HttpMethod.PATCH, "/api/splits/settle/" + binas, me, null);
        create("/api/splits", split(dinner, null, 100.0, null, null));
        assertThat(call(HttpMethod.DELETE, "/api/transactions/" + dinner, me, null).status()).isEqualTo(200);
        assertThat(call(HttpMethod.DELETE, "/api/contacts/" + asha, me, null).status()).isEqualTo(200);

        revertLatest("DELETE");

        assertThat(get("/api/transactions/" + dinner).path("amount").asDouble()).isEqualTo(1200);
        Map<Long, JsonNode> restored = splitsByContact();
        assertThat(restored).containsOnlyKeys(bina, NO_CONTACT);
        assertThat(restored.get(bina).path("amount").asDouble()).isEqualTo(450.50);
        assertThat(restored.get(bina).path("isSettled").asInt()).isEqualTo(1);
        assertThat(restored.get(NO_CONTACT).path("amount").asDouble()).isEqualTo(100);
    }

    // -------------------------------------------------------------- transfers

    @Test
    void turningAnExpenseIntoATransfer_removesItsSplits_andUndoingItBringsThemBack() throws Exception {
        long bank = createBank();
        long ashas = createSplit(asha, 300, 1.0, 4.0);
        createSplit(bina, 450.50, null, null);
        call(HttpMethod.PATCH, "/api/splits/settle/" + ashas, me, null);
        JsonNode before = get("/api/transactions/" + dinner);
        LocalDate today = LocalDate.now();
        String inTheBank = "/api/accounts/" + bank + "/transactions?month=" + today.getMonthValue() + "&year=" + today.getYear();

        long incoming = turnDinnerIntoTransfer(bank);

        assertThat(get("/api/splits")).isEmpty();
        assertThat(get("/api/splits/unsettled")).isEmpty();
        assertThat(get(inTheBank).path("transactions")).hasSize(1);

        revertLatest("UPDATE");

        assertThat(get("/api/transactions/" + dinner)).isEqualTo(before);
        Map<Long, JsonNode> splits = splitsByContact();
        assertThat(splits).containsOnlyKeys(asha, bina);
        assertSplit(splits.get(asha), splits.get(asha).path("id").asLong(), 300, 1.0, 4.0);
        assertThat(splits.get(asha).path("isSettled").asInt()).isEqualTo(1);
        assertSplit(splits.get(bina), splits.get(bina).path("id").asLong(), 450.50, null, null);
        assertThat(splits.get(bina).path("isSettled").asInt()).isZero();

        // The money is not in the bank anymore, either.
        assertThat(call(HttpMethod.GET, "/api/transactions/" + incoming, me, null).status()).isEqualTo(404);
        assertThat(get(inTheBank).path("transactions")).isEmpty();
    }

    /**
     * A transfer that was an expense for a while has another incoming transaction than before.
     */
    @Test
    void undoingBothConversionsOfATransfer_leavesOnlyItsOwnTransactions() throws Exception {
        long bank = createBank();
        dinner = createTransfer(bank, "INR", 100, 1);
        JsonNode outgoing = get("/api/transactions/" + dinner);
        long firstIncoming = outgoing.path("linkedTransactionId").asLong();
        editDinner("Dinner", 1200);
        createSplit(asha, 300, 1.0, 4.0);
        long secondIncoming = turnDinnerIntoTransfer(bank);
        assertThat(secondIncoming).isNotEqualTo(firstIncoming);

        // The oldest of the two changes, so this undoes both at once.
        JsonNode updates = get("/api/transactions/" + dinner + "/history?operation=UPDATE");
        assertThat(updates).hasSize(2);
        revert(updates.get(1).path("id").asLong());

        assertThat(get("/api/transactions/" + dinner)).isEqualTo(outgoing);
        assertThat(get("/api/transactions/" + firstIncoming).path("linkedTransactionId").asLong()).isEqualTo(dinner);
        assertThat(call(HttpMethod.GET, "/api/transactions/" + secondIncoming, me, null).status()).isEqualTo(404);
        assertThat(get("/api/splits")).isEmpty();
    }

    /**
     * Expenses that were turned into transfers before that removed the splits still have them.
     */
    @Test
    void updatingTheBackend_removesTheSplitsThatTransfersStillHave() throws Exception {
        createSplit(asha, 300, 1.0, 4.0);
        createOldTransferWithSplit();
        assertThat(get("/api/splits/contact/" + asha + "/unsettled")).hasSize(2);

        // As if this database had last been used by the version before.
        database.update("DELETE FROM databasechangelog WHERE id = '010-remove-splits-of-transfers'");
        // It remembers that this database is up to date if another test has checked that already.
        Scope.getCurrentScope().getSingleton(FastCheckService.class).clearCache();
        liquibase.afterPropertiesSet();

        JsonNode owed = get("/api/splits/contact/" + asha + "/unsettled");
        assertThat(owed).hasSize(1);
        assertThat(owed.get(0).path("transactionId").asLong()).isEqualTo(dinner);
        assertThat(get("/api/splits")).hasSize(1);
    }

    /**
     * The history still has the splits of such a transfer. They must not come back from there.
     */
    @ParameterizedTest
    @ValueSource(strings = {"UPDATE", "DELETE"})
    void undoingAChangeOfATransfer_doesNotBringSplitsBack(String operation) throws Exception {
        long transfer = createOldTransferWithSplit();
        Reply change = operation.equals("DELETE")
                ? call(HttpMethod.DELETE, "/api/transactions/" + transfer, me, null)
                : call(HttpMethod.PUT, "/api/transactions/" + transfer, me, Map.of("name", "Renamed"));
        assertThat(change.status()).isEqualTo(200);

        JsonNode history = get("/api/transactions/" + transfer + "/history?operation=" + operation);
        revert(history.get(0).path("id").asLong());

        JsonNode restored = get("/api/transactions/" + transfer);
        assertThat(restored.path("name").asText()).isEqualTo("To the bank");
        assertThat(get("/api/transactions/" + restored.path("linkedTransactionId").asLong())
                .path("linkedTransactionId").asLong()).isEqualTo(transfer);
        assertThat(get("/api/splits/transaction/" + transfer)).isEmpty();
        assertThat(get("/api/splits/contact/" + asha + "/unsettled")).isEmpty();
    }

    /**
     * Both halves of a transfer stay, however far back it goes.
     */
    @ParameterizedTest
    @ValueSource(strings = {"UPDATE", "CREATE"})
    void undoingAnEditOfATransfer_keepsBothOfItsTransactions(String operation) throws Exception {
        long bank = createBank();
        long outgoing = createTransfer(bank, "INR", 100, 1);
        long incoming = get("/api/transactions/" + outgoing).path("linkedTransactionId").asLong();
        assertThat(call(HttpMethod.PUT, "/api/transactions/" + outgoing, me,
                Map.of("transactionType", 3, "toAccountId", bank, "originalAmount", 250)).status()).isEqualTo(200);

        JsonNode history = get("/api/transactions/" + outgoing + "/history?operation=" + operation);
        assertThat(call(HttpMethod.POST, "/api/transactions/history/" + history.get(0).path("id").asLong() + "/revert",
                me, null).status()).isEqualTo(200);

        JsonNode reverted = get("/api/transactions/" + outgoing);
        assertThat(reverted.path("originalAmount").asDouble()).isEqualTo(100);
        assertThat(reverted.path("linkedTransactionId").asLong()).isEqualTo(incoming);
        assertThat(get("/api/transactions/" + incoming).path("linkedTransactionId").asLong()).isEqualTo(outgoing);
    }

    @ParameterizedTest(name = "type {0}")
    @ValueSource(ints = {1, 2})
    void turningATransferIntoAnExpenseOrIncome_takesOverAllFields(int type) throws Exception {
        long bank = createBank();
        long transfer = createTransfer(bank, "INR", 100, 1);
        long incoming = get("/api/transactions/" + transfer).path("linkedTransactionId").asLong();
        String date = LocalDate.now().minusDays(40) + "T08:30:00";

        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + transfer, me, Map.of(
                "transactionType", type,
                "name", "Trip",
                "comments", "With Asha",
                "date", date + ".000",
                "accountId", bank,
                "categoryId", categoryId,
                "originalCurrency", "USD",
                "originalAmount", 50,
                "exchangeRate", 80));

        assertThat(reply.status()).isEqualTo(200);
        JsonNode converted = get("/api/transactions/" + transfer);
        assertThat(converted.path("transactionType").asInt()).isEqualTo(type);
        assertThat(converted.path("name").asText()).isEqualTo("Trip");
        assertThat(converted.path("comments").asText()).isEqualTo("With Asha");
        assertThat(converted.path("date").asText()).startsWith(date);
        assertThat(converted.path("accountId").asLong()).isEqualTo(bank);
        assertThat(converted.path("categoryId").asLong()).isEqualTo(categoryId);
        assertThat(converted.path("originalCurrency").asText()).isEqualTo("USD");
        assertThat(converted.path("originalAmount").asDouble()).isEqualTo(50);
        assertThat(converted.path("exchangeRate").asDouble()).isEqualTo(80);
        assertThat(converted.path("amount").asDouble()).isEqualTo(4000);
        assertThat(converted.path("isCountable").asInt()).isEqualTo(1);
        assertThat(converted.path("linkedTransactionId").isNull()).isTrue();
        assertThat(call(HttpMethod.GET, "/api/transactions/" + incoming, me, null).status()).isEqualTo(404);
    }

    @Test
    void turningATransferIntoAnExpense_keepsWhatTheRequestDoesNotHave() throws Exception {
        long transfer = createTransfer(createBank(), "USD", 50, 80);
        JsonNode before = get("/api/transactions/" + transfer);

        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + transfer, me,
                Map.of("transactionType", 1, "categoryId", categoryId, "originalAmount", 60));

        assertThat(reply.status()).isEqualTo(200);
        JsonNode converted = get("/api/transactions/" + transfer);
        assertThat(converted.path("amount").asDouble()).isEqualTo(4800);
        for (String field : List.of("name", "comments", "date", "accountId", "originalCurrency", "exchangeRate")) {
            assertThat(converted.path(field)).as(field).isEqualTo(before.path(field));
        }
    }

    /**
     * As in any other update of an expense: a rate belongs to its currency.
     */
    @Test
    void turningATransferIntoAnExpense_looksUpTheRateOfANewCurrency() throws Exception {
        long transfer = createTransfer(createBank(), "USD", 50, 80);

        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + transfer, me,
                Map.of("transactionType", 1, "categoryId", categoryId, "originalCurrency", "INR"));

        assertThat(reply.status()).isEqualTo(200);
        assertThat(get("/api/transactions/" + transfer).path("exchangeRate").asDouble()).isEqualTo(1);
    }

    @Test
    void turningATransferIntoAnExpense_checksTheFields() throws Exception {
        long transfer = createTransfer(createBank(), "INR", 100, 1);
        JsonNode before = get("/api/transactions/" + transfer);
        Person stranger = createPerson();
        long theirAccount = call(HttpMethod.POST, "/api/accounts", stranger, Map.of("name", "Theirs", "currency", "INR"))
                .result().path("id").asLong();
        long theirCategory = call(HttpMethod.POST, "/api/categories", stranger, Map.of("name", "Theirs", "categoryType", "EXPENSE"))
                .result().path("id").asLong();

        assertThat(convert(transfer, "accountId", theirAccount).status()).isEqualTo(401);
        assertThat(convert(transfer, "categoryId", theirCategory).status()).isEqualTo(401);
        assertThat(convert(transfer, "originalAmount", 0).status()).isEqualTo(400);
        assertThat(convert(transfer, "exchangeRate", -1).status()).isEqualTo(400);

        assertThat(get("/api/transactions/" + transfer)).isEqualTo(before);
        long incoming = before.path("linkedTransactionId").asLong();
        assertThat(get("/api/transactions/" + incoming).path("linkedTransactionId").asLong()).isEqualTo(transfer);
    }

    // --------------------------------------------------------------- refusing

    @ParameterizedTest(name = "amount {0}, weight {1} of {2}")
    @CsvSource({
            // The weights only make sense together.
            "300, 1, ",
            "300, , 4",
            // Nobody can weigh more than everyone together, or nothing at all.
            "300, 5, 4",
            "300, 0, 4",
            "300, -1, 4",
            "300, 1, 0",
            // The amount is needed in any case.
            ", 1, 4",
            "0, 1, 4",
            "-300, 1, 4",
    })
    void invalidSplits_areRefused(Double amount, Double weight, Double totalWeight) throws Exception {
        assertThat(call(HttpMethod.POST, "/api/splits", me, split(dinner, asha, amount, weight, totalWeight)).status())
                .isEqualTo(400);
        assertThat(get("/api/splits")).isEmpty();
    }

    /**
     * You can leave the whole amount to your contacts.
     */
    @Test
    void aContactCanHaveAllOfTheWeight() throws Exception {
        long id = createSplit(asha, 1200, 3.0, 3.0);

        assertSplit(get("/api/splits/" + id), id, 1200, 3.0, 3.0);
    }

    @Test
    void somebodyElse_canNeitherSeeNorChangeSplits() throws Exception {
        long id = createSplit(asha, 300, 1.0, 4.0);
        Person stranger = createPerson();

        for (String path : List.of(
                "/api/splits/" + id,
                "/api/splits/transaction/" + dinner,
                "/api/splits/contact/" + asha,
                "/api/splits/contact/" + asha + "/unsettled")) {
            assertThat(call(HttpMethod.GET, path, stranger, null).status()).as(path).isEqualTo(401);
        }
        assertThat(call(HttpMethod.GET, "/api/splits", stranger, null).result()).isEmpty();
        assertThat(call(HttpMethod.POST, "/api/splits", stranger, split(dinner, null, 100.0, 1.0, 2.0)).status())
                .isEqualTo(401);
        assertThat(call(HttpMethod.PATCH, "/api/splits/settle/" + id, stranger, null).status()).isEqualTo(401);
        assertThat(call(HttpMethod.PATCH, "/api/splits/unsettle/" + id, stranger, null).status()).isEqualTo(401);
        assertThat(call(HttpMethod.DELETE, "/api/splits/" + id, stranger, null).status()).isEqualTo(401);
        assertThat(call(HttpMethod.GET, "/api/splits/" + id, null, null).status()).isEqualTo(401);

        JsonNode mine = get("/api/splits/transaction/" + dinner);
        assertThat(mine).hasSize(1);
        assertSplit(mine.get(0), id, 300, 1.0, 4.0);
        assertThat(mine.get(0).path("isSettled").asInt()).isZero();
    }

    @Test
    void aSplitWithSomebodyElsesContact_isRefused() throws Exception {
        Person stranger = createPerson();
        long theirContact = call(HttpMethod.POST, "/api/contacts", stranger, Map.of("name", "Theirs"))
                .result().path("id").asLong();

        assertThat(call(HttpMethod.POST, "/api/splits", me, split(dinner, theirContact, 300.0, 1.0, 4.0)).status())
                .isEqualTo(401);
        assertThat(get("/api/splits")).isEmpty();
    }

    /**
     * The server knows who is logged in, whatever the request says.
     */
    @Test
    void aSplitAlwaysBelongsToWhoeverIsLoggedIn() throws Exception {
        Person stranger = createPerson();
        Map<String, Object> request = split(dinner, asha, 300.0, 1.0, 4.0);
        request.put("userId", stranger.id());

        assertThat(call(HttpMethod.POST, "/api/splits", me, request).result().path("userId").asText())
                .isEqualTo(me.id());
        assertThat(call(HttpMethod.GET, "/api/splits", stranger, null).result()).isEmpty();
    }

    @Test
    void anIdInTheRequest_isIgnored() throws Exception {
        long existing = createSplit(asha, 300, 1.0, 4.0);
        Map<String, Object> request = split(dinner, bina, 450.50, null, null);
        request.put("id", existing);

        long created = create("/api/splits", request);

        assertThat(created).isNotEqualTo(existing);
        assertThat(get("/api/splits/transaction/" + dinner)).hasSize(2);
        assertSplit(get("/api/splits/" + existing), existing, 300, 1.0, 4.0);
        assertSplit(get("/api/splits/" + created), created, 450.50, null, null);
    }

    // ---------------------------------------------------------------- helpers

    private Map<String, Object> expense(String name, double amount) {
        return Map.of(
                "transactionType", 1,
                "name", name,
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", accountId,
                "categoryId", categoryId,
                "originalCurrency", "INR",
                "originalAmount", amount,
                "exchangeRate", 1);
    }

    private Map<String, Object> split(long transactionId, Long contactId, Double amount, Double weight, Double totalWeight) {
        Map<String, Object> split = new HashMap<>();
        split.put("transactionId", transactionId);
        split.put("userId", me.id());
        split.put("contactId", contactId);
        split.put("amount", amount);
        split.put("weight", weight);
        split.put("totalWeight", totalWeight);
        return split;
    }

    private long createSplit(long contactId, double amount, Double weight, Double totalWeight) throws Exception {
        return create("/api/splits", split(dinner, contactId, amount, weight, totalWeight));
    }

    private long createBank() throws Exception {
        return create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
    }

    /**
     * @return the outgoing one of its two transactions
     */
    private long createTransfer(long toAccountId, String currency, double amount, double exchangeRate) throws Exception {
        return create("/api/transactions", Map.of(
                "transactionType", 3,
                "name", "To the bank",
                "comments", "Savings",
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", accountId,
                "toAccountId", toAccountId,
                "originalCurrency", currency,
                "originalAmount", amount,
                "exchangeRate", exchangeRate));
    }

    /**
     * A transfer like the ones that were made from an expense and kept its splits.
     */
    private long createOldTransferWithSplit() throws Exception {
        long transfer = createTransfer(createBank(), "INR", 100, 1);
        create("/api/splits", split(transfer, asha, 50.0, null, null));
        return transfer;
    }

    /**
     * @return the incoming one of its two transactions
     */
    private long turnDinnerIntoTransfer(long toAccountId) throws Exception {
        Reply reply = call(HttpMethod.PUT, "/api/transactions/" + dinner, me,
                Map.of("transactionType", 3, "toAccountId", toAccountId, "name", "To the bank"));
        assertThat(reply.status()).isEqualTo(200);
        long incoming = get("/api/transactions/" + dinner).path("linkedTransactionId").asLong();
        assertThat(get("/api/transactions/" + incoming).path("accountId").asLong()).isEqualTo(toAccountId);
        return incoming;
    }

    /**
     * Turns a transfer into an expense with one {@code field} that is not as it should be.
     */
    private Reply convert(long transfer, String field, Object value) throws Exception {
        Map<String, Object> request = new HashMap<>(expense("Trip", 100));
        request.put(field, value);
        return call(HttpMethod.PUT, "/api/transactions/" + transfer, me, request);
    }

    private void deleteSplit(long id) throws Exception {
        assertThat(call(HttpMethod.DELETE, "/api/splits/" + id, me, null).status()).isEqualTo(200);
    }

    /**
     * Like the app, which changes the splits after this with requests of their own.
     */
    private void editDinner(String name, double amount) throws Exception {
        assertThat(call(HttpMethod.PUT, "/api/transactions/" + dinner, me, expense(name, amount)).status())
                .isEqualTo(200);
    }

    /**
     * The splits of the dinner. Fails if a contact has more than one.
     */
    private Map<Long, JsonNode> splitsByContact() throws Exception {
        Map<Long, JsonNode> byContact = new HashMap<>();
        for (JsonNode split : get("/api/splits/transaction/" + dinner)) {
            assertThat(byContact.put(split.path("contactId").asLong(), split)).isNull();
        }
        return byContact;
    }

    /**
     * Undoes the last change of the dinner that was an {@code operation}.
     */
    private void revertLatest(String operation) throws Exception {
        revert(get("/api/transactions/" + dinner + "/history?operation=" + operation).get(0).path("id").asLong());
    }

    private void revert(long historyId) throws Exception {
        assertThat(call(HttpMethod.POST, "/api/transactions/history/" + historyId + "/revert", me, null).status())
                .isEqualTo(200);
    }

    private static void assertSplit(JsonNode split, long id, double amount, Double weight, Double totalWeight) {
        assertThat(split.path("id").asLong()).isEqualTo(id);
        assertThat(split.path("amount").asDouble()).isEqualTo(amount);
        assertThat(numberOrNull(split.path("weight"))).isEqualTo(weight);
        assertThat(numberOrNull(split.path("totalWeight"))).isEqualTo(totalWeight);
    }

    private static Double numberOrNull(JsonNode value) {
        return value.isNull() ? null : value.asDouble();
    }
}
