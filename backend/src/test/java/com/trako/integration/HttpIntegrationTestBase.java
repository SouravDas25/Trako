package com.trako.integration;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.trako.repositories.UsersRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.ActiveProfiles;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * For end-to-end tests: a real server on a random port, called over HTTP like the app does.
 * <p>
 * Unlike in a test that runs in one transaction, every request here has a Hibernate session of its
 * own, so this also covers what lazy loading does to a response. Nothing rolls back, so each test
 * deletes the users it created.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
public abstract class HttpIntegrationTestBase {

    private static final String PASSWORD = "password";
    /**
     * Seeded by GlobalStartupSeeder in the dev and test profiles.
     */
    private static final String ADMIN_EMAIL = "admin@mail.com";

    @Autowired
    private TestRestTemplate http;

    @Autowired
    private ObjectMapper json;

    /**
     * For cleaning up only: there is no endpoint that deletes a user.
     */
    @Autowired
    private UsersRepository usersRepository;

    private final List<Person> people = new ArrayList<>();

    /**
     * Who is logged in, unless a test says otherwise.
     */
    protected Person me;

    protected record Person(String id, String token) {
    }

    protected record Reply(int status, JsonNode result, String message) {
    }

    @BeforeEach
    void createMe() throws Exception {
        me = createPerson();
    }

    @AfterEach
    void deleteCreatedPeople() throws Exception {
        for (Person person : people) {
            assertThat(call(HttpMethod.DELETE, "/api/user/data", person, null).status()).isEqualTo(200);
            usersRepository.deleteById(person.id());
        }
    }

    protected Person createPerson() throws Exception {
        String email = "e2e_" + UUID.randomUUID() + "@example.com";
        Person admin = new Person(null, logIn(ADMIN_EMAIL));
        Reply created = call(HttpMethod.POST, "/api/user/create", admin, Map.of(
                "name", "Test User",
                "phoneNo", String.valueOf(ThreadLocalRandom.current().nextLong(1_000_000_000L, 10_000_000_000L)),
                "email", email,
                "password", PASSWORD,
                "isShadow", 0));
        assertThat(created.status()).isEqualTo(200);
        Person person = new Person(created.result().asText(), logIn(email));
        people.add(person);
        return person;
    }

    private String logIn(String email) throws Exception {
        ResponseEntity<String> reply = http.postForEntity(
                "/api/login", Map.of("username", email, "password", PASSWORD), String.class);
        assertThat(reply.getStatusCode().value()).isEqualTo(200);
        return json.readTree(reply.getBody()).path("token").asText();
    }

    protected long create(String path, Object body) throws Exception {
        Reply reply = call(HttpMethod.POST, path, me, body);
        assertThat(reply.status()).as(path).isEqualTo(200);
        return reply.result().path("id").asLong();
    }

    protected JsonNode get(String path) throws Exception {
        Reply reply = call(HttpMethod.GET, path, me, null);
        assertThat(reply.status()).as(path).isEqualTo(200);
        return reply.result();
    }

    /**
     * @param person who is logged in, or null to send no Authorization header
     */
    protected Reply call(HttpMethod method, String path, Person person, Object body) throws Exception {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        if (person != null) {
            headers.setBearerAuth(person.token());
        }
        ResponseEntity<String> response = http.exchange(path, method, new HttpEntity<>(body, headers), String.class);
        String text = response.getBody();
        // Not every refusal has a JSON body.
        JsonNode reply = text != null && text.startsWith("{") ? json.readTree(text) : json.nullNode();
        return new Reply(response.getStatusCode().value(), reply.path("result"), reply.path("message").asText());
    }
}
