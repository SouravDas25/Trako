package com.trako.integration.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.PlainJWT;
import com.trako.integration.auth.TrackoClient.Reply;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.time.Instant;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Access tokens from an external auth server, next to password login.
 */
public class ExternalAuthIntegrationTest extends ExternalAuthHttpTestBase {

    private TestUser user;
    private String subject;

    @BeforeEach
    void linkUser() throws Exception {
        user = createUser();
        subject = UUID.randomUUID().toString();
        assertEquals(200, link(user, subject).status());
    }

    // ---------------------------------------------------------------------------------------------
    // Accepted tokens
    // ---------------------------------------------------------------------------------------------

    @Test
    public void accessTokenOfLinkedUserIsAccepted() throws Exception {
        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));
    }

    @Test
    public void rfc9068TokenTypeIsAcceptedInAnyCase() throws Exception {
        JWTClaimsSet claims = AUTH_SERVER.accessTokenClaims(subject).build();

        assertLoggedInAs(user, tracko, AUTH_SERVER.sign(claims, "at+jwt"));
        assertLoggedInAs(user, tracko, AUTH_SERVER.sign(claims, "AT+JWT"));
    }

    @Test
    public void passwordLoginStillWorks() throws Exception {
        assertLoggedInAs(user, tracko, tracko.loginToken(user.phoneNo(), PASSWORD));
    }

    @Test
    public void tokenOfNewKeyIsAcceptedRightAfterRotation() throws Exception {
        String oldKeyToken = AUTH_SERVER.accessToken(subject);
        assertLoggedInAs(user, tracko, oldKeyToken); // the keys are cached now

        AUTH_SERVER.rotateKey();

        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));
        assertLoggedInAs(user, tracko, oldKeyToken);
    }

    @Test
    public void authServerOutageOnlyAffectsUnknownKeys() throws Exception {
        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject)); // the keys are cached now

        String unknownKeyToken;
        AUTH_SERVER.setOnline(false);
        try {
            assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));

            AUTH_SERVER.rotateKey();
            unknownKeyToken = AUTH_SERVER.accessToken(subject);
            assertRejected(tracko, unknownKeyToken);
        } finally {
            AUTH_SERVER.setOnline(true);
        }
        assertLoggedInAs(user, tracko, unknownKeyToken);
    }

    // ---------------------------------------------------------------------------------------------
    // Rejected tokens. The subject is linked, so only the named defect can be the reason.
    // ---------------------------------------------------------------------------------------------

    @Test
    public void tokenForAnotherApplicationIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.sign(AUTH_SERVER.accessTokenClaims(subject)
                .audience(List.of("https://other-app.test/api", StubAuthServer.SHARED_AUDIENCE)).build()));
    }

    @Test
    public void tokenWithOnlyTheSharedAudienceIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.sign(AUTH_SERVER.accessTokenClaims(subject)
                .audience(List.of(StubAuthServer.SHARED_AUDIENCE)).build()));
    }

    @Test
    public void idTokenIsRejected() throws Exception {
        Instant now = Instant.now();
        assertRejected(tracko, AUTH_SERVER.sign(new JWTClaimsSet.Builder()
                .issuer(AUTH_SERVER.issuer())
                .subject(subject)
                .audience(List.of(StubAuthServer.CLIENT_ID))
                .issueTime(Date.from(now))
                .expirationTime(Date.from(now.plusSeconds(600)))
                .claim("nonce", UUID.randomUUID().toString())
                .build()));
    }

    @Test
    public void tokenOfAnotherIssuerIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.sign(AUTH_SERVER.accessTokenClaims(subject)
                .issuer(AUTH_SERVER.issuer().replace("tenant.test", "other-tenant.test")).build()));
    }

    @Test
    public void expiredTokenIsRejected() throws Exception {
        Instant now = Instant.now();
        assertRejected(tracko, AUTH_SERVER.sign(AUTH_SERVER.accessTokenClaims(subject)
                .issueTime(Date.from(now.minusSeconds(3600)))
                .notBeforeTime(Date.from(now.minusSeconds(3600)))
                .expirationTime(Date.from(now.minusSeconds(600))).build()));
    }

    @Test
    public void tokenWithoutExpiryIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.sign(AUTH_SERVER.accessTokenClaims(subject).expirationTime(null).build()));
    }

    @Test
    public void badSignatureIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.signWithForeignKey(AUTH_SERVER.accessTokenClaims(subject).build()));
    }

    @Test
    public void symmetricSignatureMadeWithThePublicKeyIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.signWithPublicKeyAsSecret(AUTH_SERVER.accessTokenClaims(subject).build()));
    }

    @Test
    public void unsignedTokenIsRejected() throws Exception {
        assertRejected(tracko, new PlainJWT(AUTH_SERVER.accessTokenClaims(subject).build()).serialize());
    }

    @Test
    public void validTokenWithoutALinkOrUserInfoIsRejected() throws Exception {
        assertRejected(tracko, AUTH_SERVER.accessToken(UUID.randomUUID().toString()));
        // The auth server uses this subject for machine tokens.
        assertRejected(tracko, AUTH_SERVER.accessToken("oauth"));
    }

    // ---------------------------------------------------------------------------------------------
    // Configuration and linking
    // ---------------------------------------------------------------------------------------------

    @Test
    public void configDescribesTheAuthServer() throws Exception {
        Reply config = tracko.get("/api/auth/config", null);

        assertEquals(200, config.status());
        assertEquals(new ObjectMapper().valueToTree(Map.of(
                "localLoginEnabled", true,
                "external", Map.of(
                        "issuer", AUTH_SERVER.issuer(),
                        "clientId", StubAuthServer.CLIENT_ID,
                        "resource", StubAuthServer.RESOURCE,
                        "scopes", List.of("openid", "email", "profile", "offline_access")))), config.result());
    }

    @Test
    public void linkingTheSameLoginAgainSucceeds() throws Exception {
        assertEquals(200, link(user, subject).status());
        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));
    }

    @Test
    public void loginLinkedToAnotherUserIsAConflict() throws Exception {
        assertEquals(409, link(createUser(), subject).status());
        assertLoggedInAs(user, tracko, AUTH_SERVER.accessToken(subject));
    }

    @Test
    public void linkingAnUnknownUserIsNotFound() throws Exception {
        TestUser unknown = new TestUser(UUID.randomUUID().toString(), null, null);
        assertEquals(404, link(unknown, UUID.randomUUID().toString()).status());
    }

    @Test
    public void linkingNeedsAUsableSubject() throws Exception {
        assertEquals(400, link(user, "").status());
        assertEquals(400, link(user, "   ").status());
        assertEquals(400, link(user, "x".repeat(256)).status());
        assertEquals(400, tracko.post("/api/user/" + user.id() + "/identities", adminToken, Map.of()).status());
    }

    @Test
    public void onlyAdminsCanLink() throws Exception {
        String userToken = tracko.loginToken(user.phoneNo(), PASSWORD);
        String otherSubject = UUID.randomUUID().toString();

        Reply reply = tracko.post("/api/user/" + user.id() + "/identities", userToken, Map.of("subject", otherSubject));

        assertEquals(401, reply.status());
        assertRejected(tracko, AUTH_SERVER.accessToken(otherSubject));
    }

    @Test
    public void resettingUserDataKeepsTheLink() throws Exception {
        String token = AUTH_SERVER.accessToken(subject);

        assertEquals(200, tracko.delete("/api/user/data", token).status());

        assertLoggedInAs(user, tracko, token);
    }
}
