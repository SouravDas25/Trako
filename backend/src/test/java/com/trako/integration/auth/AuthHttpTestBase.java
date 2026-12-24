package com.trako.integration.auth;

import com.trako.integration.auth.TrackoClient.Reply;
import com.trako.repositories.UsersRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.ActiveProfiles;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;

import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * End-to-end tests of login: a real server on a random port, called over HTTP.
 * <p>
 * Nothing rolls back here, and all tests in the JVM share one database, so the users that a test
 * creates are deleted afterwards. Their external logins go with them (ON DELETE CASCADE).
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("test")
abstract class AuthHttpTestBase {

    protected static final String PASSWORD = "password";
    /**
     * Seeded by GlobalStartupSeeder in the dev and test profiles.
     */
    private static final String ADMIN_EMAIL = "admin@mail.com";

    @LocalServerPort
    private int port;

    /**
     * For cleaning up only: there is no endpoint that deletes a user.
     */
    @Autowired
    private UsersRepository usersRepository;

    private final List<String> createdUserIds = new ArrayList<>();

    protected TrackoClient tracko;
    protected String adminToken;

    protected record TestUser(String id, String phoneNo, String email) {
    }

    @BeforeEach
    void logInAsAdmin() throws Exception {
        tracko = new TrackoClient(port);
        adminToken = tracko.loginToken(ADMIN_EMAIL, PASSWORD);
    }

    @AfterEach
    void deleteCreatedUsers() {
        createdUserIds.forEach(usersRepository::deleteById);
    }

    protected TestUser createUser() throws Exception {
        String phoneNo = String.valueOf(ThreadLocalRandom.current().nextLong(1_000_000_000L, 10_000_000_000L));
        String email = "auth_" + UUID.randomUUID() + "@example.com";
        Reply created = tracko.post("/api/user/create", adminToken, Map.of(
                "name", "Auth Test User",
                "phoneNo", phoneNo,
                "email", email,
                "password", PASSWORD,
                "isShadow", 0));
        assertEquals(200, created.status());
        String id = created.result().asText();
        deleteAfterwards(id);
        return new TestUser(id, phoneNo, email);
    }

    protected void deleteAfterwards(String userId) {
        createdUserIds.add(userId);
    }

    protected Reply link(TestUser user, String subject) throws Exception {
        return tracko.post("/api/user/" + user.id() + "/identities", adminToken, Map.of("subject", subject));
    }

    protected static void assertLoggedInAs(TestUser user, TrackoClient server, String token) throws Exception {
        Reply me = server.get("/api/user/me", token);
        assertEquals(200, me.status());
        assertEquals(user.id(), me.result().path("id").asText());
    }

    protected static void assertRejected(TrackoClient server, String token) throws Exception {
        assertEquals(401, server.get("/api/user/me", token).status());
    }
}
