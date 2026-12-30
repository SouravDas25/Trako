package com.trako.integration.transaction;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end test of searching for a word that is spelled differently in another field.
 */
public class SimilarWordSearchHttpIntegrationTest extends HttpIntegrationTestBase {

    @Test
    void aFieldWithOneLetterMore_isMarkedAsFound() throws Exception {
        create("/api/transactions", Map.of(
                "transactionType", 1,
                "name", "Wifi",
                "date", LocalDate.now() + "T12:00:00.000",
                "accountId", create("/api/accounts", Map.of("name", "Cash", "currency", "INR")),
                "categoryId", create("/api/categories", Map.of("name", "Wi-Fi", "categoryType", "EXPENSE")),
                "originalCurrency", "INR",
                "originalAmount", 100,
                "exchangeRate", 1));

        JsonNode hit = get("/api/transactions/search?query=wifi").path("results").get(0);

        assertThat(hit.path("matchedFields")).extracting(JsonNode::asText).containsExactly("name", "category");
        assertThat(hit.path("highlights").path("category").asText()).isEqualTo("<em>Wi-Fi</em>");
    }
}
