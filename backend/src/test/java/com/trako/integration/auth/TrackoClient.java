package com.trako.integration.auth;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.MissingNode;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Calls a running Tracko server over HTTP, the way its apps do.
 */
final class TrackoClient {

    private static final HttpClient HTTP = HttpClient.newBuilder()
            .version(HttpClient.Version.HTTP_1_1)
            .connectTimeout(Duration.ofSeconds(10))
            .build();
    private static final ObjectMapper JSON = new ObjectMapper();

    private final String baseUrl;

    TrackoClient(int port) {
        this.baseUrl = "http://localhost:" + port;
    }

    record Reply(int status, JsonNode body) {
        JsonNode result() {
            return body.path("result");
        }
    }

    /**
     * @param token bearer token, or null to send no Authorization header
     */
    Reply get(String path, String token) throws Exception {
        return send(request(path, token).GET());
    }

    Reply delete(String path, String token) throws Exception {
        return send(request(path, token).DELETE());
    }

    Reply post(String path, String token, Object body) throws Exception {
        return send(request(path, token)
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(body))));
    }

    Reply login(String username, String password) throws Exception {
        return post("/api/login", null, Map.of("username", username, "password", password));
    }

    String loginToken(String username, String password) throws Exception {
        Reply reply = login(username, password);
        assertEquals(200, reply.status(), "password login of " + username);
        return reply.body().path("token").asText();
    }

    private HttpRequest.Builder request(String path, String token) {
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create(baseUrl + path)).timeout(Duration.ofSeconds(30));
        if (token != null) {
            request.header("Authorization", "Bearer " + token);
        }
        return request;
    }

    private static Reply send(HttpRequest.Builder request) throws Exception {
        HttpResponse<String> response = HTTP.send(request.build(), HttpResponse.BodyHandlers.ofString());
        // Tomcat answers a rejected request with its own error page, which is not JSON.
        JsonNode body = response.body().startsWith("{") ? JSON.readTree(response.body()) : MissingNode.getInstance();
        return new Reply(response.statusCode(), body);
    }
}
