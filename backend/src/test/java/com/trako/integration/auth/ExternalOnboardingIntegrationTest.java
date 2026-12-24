package com.trako.integration.auth;

import com.fasterxml.jackson.databind.JsonNode;
import com.trako.integration.auth.TrackoClient.Reply;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;

/**
 * The first login of someone whom no admin has linked.
 */
public class ExternalOnboardingIntegrationTest extends ExternalAuthHttpTestBase {

    private String subject;
    private String email;

    @BeforeEach
    void newLogin() {
        subject = UUID.randomUUID().toString();
        email = "new_" + UUID.randomUUID() + "@example.com";
    }

    private static String token(String subject, String email, boolean verified) {
        return AUTH_SERVER.accessTokenWithUserInfo(subject,
                Map.of("sub", subject, "name", "New User", "email", email, "email_verified", verified));
    }

    private JsonNode me(String token) throws Exception {
        Reply me = tracko.get("/api/user/me", token);
        assertEquals(200, me.status());
        return me.result();
    }

    private JsonNode meAsNewUser(String token) throws Exception {
        JsonNode me = me(token);
        deleteAfterwards(me.path("id").asText());
        return me;
    }

    @Test
    public void newUserIsCreatedOnceAndCanUseTracko() throws Exception {
        JsonNode created = meAsNewUser(token(subject, email, true));

        assertEquals(email, created.path("email").asText());
        assertEquals("New User", created.path("name").asText());
        assertEquals(0, created.path("isAdmin").asInt());

        // Without user information, so this only works through the saved link.
        String later = AUTH_SERVER.accessToken(subject);
        assertEquals(created.path("id"), me(later).path("id"));
        assertEquals(200, tracko.get("/api/accounts", later).status());
        assertEquals(200, tracko.get("/api/categories", later).status());
    }

    @Test
    public void newUserHasNoPasswordLogin() throws Exception {
        meAsNewUser(token(subject, email, true));

        assertEquals(401, tracko.login(email, PASSWORD).status());
    }

    @Test
    public void emailWithAPhoneNumberInItDoesNotOpenThatPhoneNumbersUser() throws Exception {
        TestUser other = createUser();

        JsonNode created = meAsNewUser(token(subject, other.phoneNo() + "@example.com", true));

        assertNotEquals(other.id(), created.path("id").asText());
    }

    @Test
    public void existingUserIsLinkedByVerifiedEmailInAnyCase() throws Exception {
        TestUser user = createUser();

        assertLoggedInAs(user, tracko, token(subject, user.email().toUpperCase(), true));

        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));
        assertLoggedInAs(user, tracko, tracko.loginToken(user.phoneNo(), PASSWORD));
    }

    @Test
    public void unverifiedEmailIsRejected() throws Exception {
        TestUser user = createUser();

        assertRejected(tracko, token(subject, user.email(), false));
        assertRejected(tracko, token(subject, email, false));
    }

    @Test
    public void missingEmailIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.accessTokenWithUserInfo(subject, Map.of("sub", subject)));
    }

    @Test
    public void userInfoAboutSomeoneElseIsRejected() throws Exception {
        TestUser user = createUser();

        assertRejected(tracko, AUTH_SERVER.accessTokenWithUserInfo(subject, Map.of(
                "sub", UUID.randomUUID().toString(), "email", user.email(), "email_verified", true)));
    }

    @Test
    public void secondLoginWithTheSameEmailDoesNotGetTheUser() throws Exception {
        TestUser user = createUser();
        assertLoggedInAs(user, tracko, token(subject, user.email(), true));

        assertRejected(tracko, token(UUID.randomUUID().toString(), user.email(), true));
    }

    @Test
    public void usersCannotClaimAnotherEmail() throws Exception {
        TestUser user = createUser();
        String userToken = tracko.loginToken(user.phoneNo(), PASSWORD);

        assertEquals(400, tracko.post("/api/user/me", userToken, Map.of("email", email)).status());
        assertEquals(200, tracko.post("/api/user/me", userToken,
                Map.of("name", "Renamed", "email", user.email())).status());
    }

    @Test
    public void simultaneousFirstRequestsCreateOneUser() throws Exception {
        String token = token(subject, email, true);
        List<Callable<Reply>> requests = new ArrayList<>();
        for (int i = 0; i < 6; i++) {
            requests.add(() -> tracko.get("/api/user/me", token));
        }

        Set<String> ids = new HashSet<>();
        ExecutorService executor = Executors.newFixedThreadPool(requests.size());
        try {
            for (Future<Reply> reply : executor.invokeAll(requests)) {
                assertEquals(200, reply.get().status());
                ids.add(reply.get().result().path("id").asText());
            }
        } finally {
            executor.shutdown();
            ids.forEach(this::deleteAfterwards);
        }
        assertEquals(1, ids.size());
    }
}
