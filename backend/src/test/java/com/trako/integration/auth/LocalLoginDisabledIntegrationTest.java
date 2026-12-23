package com.trako.integration.auth;

import com.trako.Application;
import com.trako.integration.auth.TrackoClient.Reply;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.web.context.WebServerApplicationContext;
import org.springframework.context.ConfigurableApplicationContext;

import java.util.Map;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;

/**
 * An owner links users while password login is on, and then turns it off.
 * <p>
 * {@code tracko} is the server before the change. {@code externalOnly} is a second server with the
 * same database and JWT secret, which is what a restart with LOCAL_LOGIN_ENABLED=false gives.
 */
public class LocalLoginDisabledIntegrationTest extends ExternalAuthHttpTestBase {

    private static ConfigurableApplicationContext externalOnlyContext;
    private static TrackoClient externalOnly;

    @BeforeAll
    static void startWithoutPasswordLogin() {
        // Tracko has to start even when the auth server is down.
        AUTH_SERVER.setOnline(false);
        try {
            externalOnlyContext = new SpringApplicationBuilder(Application.class).profiles("test").run(
                    "--server.port=0",
                    "--auth.local.enabled=false",
                    "--auth.external.issuer=" + AUTH_SERVER.issuer(),
                    "--auth.external.audience=" + StubAuthServer.RESOURCE,
                    "--auth.external.client-id=" + StubAuthServer.CLIENT_ID);
        } finally {
            AUTH_SERVER.setOnline(true);
        }
        externalOnly = new TrackoClient(((WebServerApplicationContext) externalOnlyContext).getWebServer().getPort());
    }

    @AfterAll
    static void stopWithoutPasswordLogin() {
        if (externalOnlyContext != null) {
            externalOnlyContext.close();
        }
    }

    @Test
    public void bothPasswordEndpointsAreGone() throws Exception {
        TestUser user = createUser();

        Reply login = externalOnly.login(user.phoneNo(), PASSWORD);
        Reply oauth = externalOnly.post("/api/oauth/token", null,
                Map.of("phoneNo", user.phoneNo(), "password", PASSWORD));

        assertEquals(404, login.status());
        assertEquals("Resource not found.", login.body().path("message").asText());
        assertEquals(404, oauth.status());
        assertEquals("Resource not found.", oauth.body().path("message").asText());
    }

    @Test
    public void tokenIssuedByTrackoIsRejected() throws Exception {
        TestUser user = createUser();
        String trackoToken = tracko.loginToken(user.phoneNo(), PASSWORD);

        assertLoggedInAs(user, tracko, trackoToken);
        assertRejected(externalOnly, trackoToken);
    }

    @Test
    public void linkedUserCanStillLogIn() throws Exception {
        TestUser user = createUser();
        String subject = UUID.randomUUID().toString();
        assertEquals(200, link(user, subject).status());

        assertLoggedInAs(user, externalOnly, AUTH_SERVER.accessToken(subject));
    }

    @Test
    public void configSaysPasswordLoginIsOff() throws Exception {
        Reply config = externalOnly.get("/api/auth/config", null);

        assertEquals(200, config.status());
        assertFalse(config.result().path("localLoginEnabled").asBoolean(true));
        assertEquals(AUTH_SERVER.issuer(), config.result().path("external").path("issuer").asText());
    }
}
