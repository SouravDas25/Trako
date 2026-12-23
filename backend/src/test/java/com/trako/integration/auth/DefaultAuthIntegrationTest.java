package com.trako.integration.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.trako.integration.auth.TrackoClient.Reply;
import org.junit.jupiter.api.Test;

import java.util.Map;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Without any auth settings, only password login exists.
 */
public class DefaultAuthIntegrationTest extends AuthHttpTestBase {

    @Test
    public void configOffersOnlyPasswordLogin() throws Exception {
        Reply config = tracko.get("/api/auth/config", null);

        assertEquals(200, config.status());
        assertEquals(new ObjectMapper().readTree("{\"localLoginEnabled\": true, \"external\": null}"), config.result());
    }

    @Test
    public void bothPasswordEndpointsIssueWorkingTokens() throws Exception {
        TestUser user = createUser();

        assertLoggedInAs(user, tracko, tracko.loginToken(user.phoneNo(), PASSWORD));

        Reply oauth = tracko.post("/api/oauth/token", null, Map.of("phoneNo", user.phoneNo(), "password", PASSWORD));
        assertEquals(200, oauth.status());
        assertLoggedInAs(user, tracko, oauth.body().path("token").asText());
    }

    @Test
    public void linkingNeedsAConfiguredAuthServer() throws Exception {
        assertEquals(400, link(createUser(), UUID.randomUUID().toString()).status());
    }
}
