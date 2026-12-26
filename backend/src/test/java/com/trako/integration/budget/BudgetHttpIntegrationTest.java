package com.trako.integration.budget;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of the budget.
 */
public class BudgetHttpIntegrationTest extends HttpIntegrationTestBase {

    @Test
    void aBudget_canBeSetBackToNothing() throws Exception {
        long food = create("/api/categories", Map.of("name", "Food", "categoryType", "EXPENSE"));
        double available = available();
        assertThat(allocate(food, 500).status()).isEqualTo(200);
        assertThat(available()).isEqualTo(available - 500);

        Reply reply = allocate(food, 0);

        assertThat(reply.status()).isEqualTo(200);
        assertThat(reply.result().path("allocatedAmount").asDouble()).isZero();
        assertThat(available()).isEqualTo(available);
        for (JsonNode category : get("/api/budget").path("categories")) {
            assertThat(category.path("allocatedAmount").asDouble()).isZero();
        }
    }

    @Test
    void aBudget_cannotBeNegative() throws Exception {
        long food = create("/api/categories", Map.of("name", "Food", "categoryType", "EXPENSE"));

        assertThat(allocate(food, -1).status()).isEqualTo(400);
    }

    private Reply allocate(long categoryId, double amount) throws Exception {
        LocalDate today = LocalDate.now();
        return call(HttpMethod.POST, "/api/budget/allocate", me, Map.of(
                "month", today.getMonthValue(), "year", today.getYear(), "categoryId", categoryId, "amount", amount));
    }

    private double available() throws Exception {
        return get("/api/budget/available").asDouble();
    }
}
