package com.trako.integration.monitoring;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.http.HttpMethod;

import java.time.LocalDate;
import java.util.HashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * The logs are collected outside the server, so what users enter must not be in them.
 */
@ExtendWith(OutputCaptureExtension.class)
public class LogPrivacyHttpIntegrationTest extends HttpIntegrationTestBase {

    @Test
    void creatingAUserAndLoggingIn_doesNotLogWhoItIs(CapturedOutput logs) throws Exception {
        JsonNode profile = get("/api/user/me");

        assertThat(logs).contains("GET /api/user/me -> 200");
        assertThat(logs).doesNotContain(profile.path("phoneNo").asText(), profile.path("email").asText());
    }

    @ParameterizedTest
    @CsvSource({"/api/login, username", "/api/oauth/token, phoneNo"})
    void aFailedLogin_isLoggedWithoutTheName(String path, String field, CapturedOutput logs) throws Exception {
        String phoneNo = get("/api/user/me").path("phoneNo").asText();

        assertThat(call(HttpMethod.POST, path, null, Map.of(field, phoneNo, "password", "wrong")).status())
                .isEqualTo(401);

        assertThat(logs).contains("Login failed for user " + me.id());
        assertThat(logs).doesNotContain(phoneNo);
    }

    @Test
    void aSearch_isLoggedWithoutTheSearchText(CapturedOutput logs) throws Exception {
        get("/api/transactions/search?query=dentist");

        assertThat(logs).contains("GET /api/transactions/search -> 200");
        assertThat(logs).doesNotContain("dentist");
    }

    @Test
    void aRecurringTransfer_isLoggedWithoutItsNameAndAmount(CapturedOutput logs) throws Exception {
        long cash = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        long bank = create("/api/accounts", Map.of("name", "Bank", "currency", "INR"));
        Map<String, Object> transfer = new HashMap<>(Map.of(
                "name", "Rent to Asha",
                "transactionType", 3,
                "frequency", "MONTHLY",
                "startDate", LocalDate.now() + "T00:00:00.000",
                "nextRunDate", LocalDate.now() + "T00:00:00.000",
                "accountId", cash,
                "originalCurrency", "INR",
                "originalAmount", 48213.57,
                "exchangeRate", 1));
        transfer.put("toAccountId", bank);

        long id = create("/api/recurring-transactions", transfer);

        assertThat(logs).contains("Processing recurring transaction ID: " + id);
        assertThat(logs).contains("Creating transfer from account " + cash + " to account " + bank);
        assertThat(logs).doesNotContain("Rent to Asha", "48213.57");
    }

    @Test
    void theSqlStatements_areNotLogged(CapturedOutput logs) throws Exception {
        get("/api/accounts");

        assertThat(logs).doesNotContain("org.hibernate.SQL");
    }
}
