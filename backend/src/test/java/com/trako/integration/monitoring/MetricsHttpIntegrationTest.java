package com.trako.integration.monitoring;

import com.trako.integration.HttpIntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.boot.test.autoconfigure.actuate.observability.AutoConfigureObservability;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalManagementPort;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end tests of the metrics, read over HTTP like Prometheus does.
 */
@AutoConfigureObservability(tracing = false) // Without this, Spring Boot turns the export off in tests.
public class MetricsHttpIntegrationTest extends HttpIntegrationTestBase {

    @LocalManagementPort
    private int metricsPort;

    @Test
    void eachOperation_isCountedUnderItsPath() throws Exception {
        long account = create("/api/accounts", Map.of("name", "Cash", "currency", "INR"));
        get("/api/accounts/" + account);
        get("/api/accounts/" + account);

        String request = "http_server_requests_seconds_count{.*method=\"GET\".*status=\"200\".*uri=\"/api/accounts/{id}\".*} ";
        assertThat(valueOf(request.replace("{", "\\{").replace("}", "\\}"))).isGreaterThanOrEqualTo(2);
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "jvm_memory_used_bytes",
            "process_cpu_usage",
            "tomcat_global_sent_bytes_total",
            "tomcat_global_received_bytes_total",
            "hikaricp_connections_active"
    })
    void theStateOfTheServer_isMeasured(String metric) {
        assertThat(valueOf(metric + "\\{.*application=\"trako\".*\\} ")).isNotNegative();
    }

    @Test
    void theAppPort_hasNoMetrics() throws Exception {
        assertThat(call(HttpMethod.GET, "/actuator/prometheus", null, null).status()).isEqualTo(401);
        assertThat(call(HttpMethod.GET, "/actuator/prometheus", me, null).status()).isEqualTo(404);
    }

    @ParameterizedTest
    @ValueSource(strings = {"/actuator/env", "/actuator/heapdump", "/actuator/loggers", "/api/accounts"})
    void theMetricsPort_hasNothingElse(String path) {
        assertThat(onMetricsPort(path).getStatusCode().value()).isEqualTo(401);
    }

    /**
     * @param line the start of the line, as a regular expression
     */
    private double valueOf(String line) {
        ResponseEntity<String> metrics = onMetricsPort("/actuator/prometheus");
        assertThat(metrics.getStatusCode().value()).isEqualTo(200);
        return metrics.getBody().lines()
                .filter(text -> text.matches(line + ".*"))
                .mapToDouble(text -> Double.parseDouble(text.substring(text.lastIndexOf(' ') + 1)))
                .findFirst()
                .orElseThrow(() -> new AssertionError("Not in the metrics: " + line));
    }

    private ResponseEntity<String> onMetricsPort(String path) {
        return new TestRestTemplate().getForEntity("http://localhost:" + metricsPort + path, String.class);
    }
}
