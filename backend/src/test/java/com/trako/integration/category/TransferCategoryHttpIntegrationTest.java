package com.trako.integration.category;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of the internal category for transfers, which the backend finds by its name.
 */
public class TransferCategoryHttpIntegrationTest extends HttpIntegrationTestBase {

    @Test
    void theCategoryForTransfers_canNeitherBeRenamedNorDeleted() throws Exception {
        long cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        long bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
        long transfer = create("/api/transactions", Map.of(
                "transactionType", 3,
                "name", "Savings",
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", cash,
                "toAccountId", bank,
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1));
        String category = "/api/categories/" + get("/api/transactions/" + transfer).path("categoryId").asLong();
        JsonNode before = get(category);
        assertThat(before.path("name").asText()).isEqualTo("TRANSFER");

        assertThat(call(HttpMethod.PUT, category, me, Map.of("name", "Moved", "categoryType", "EXPENSE")).status())
                .isEqualTo(400);
        // Not in use anymore, so nothing else would keep it from being deleted.
        assertThat(call(HttpMethod.DELETE, "/api/transactions/" + transfer, me, null).status()).isEqualTo(200);
        assertThat(call(HttpMethod.DELETE, category, me, null).status()).isEqualTo(400);

        assertThat(get(category)).isEqualTo(before);

        // Its type does not matter.
        assertThat(call(HttpMethod.PUT, category, me, Map.of("name", "TRANSFER", "categoryType", "INCOME")).status())
                .isEqualTo(200);
    }

    @Test
    void otherCategories_canBeChangedAndDeleted() throws Exception {
        String category = "/api/categories/"
                + create("/api/categories", Map.of("name", "Transfer", "categoryType", "EXPENSE"));

        assertThat(call(HttpMethod.PUT, category, me, Map.of("name", "Fees", "categoryType", "EXPENSE")).status())
                .isEqualTo(200);
        assertThat(get(category).path("name").asText()).isEqualTo("Fees");
        assertThat(call(HttpMethod.DELETE, category, me, null).status()).isEqualTo(200);
    }
}
