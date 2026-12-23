package com.trako.integration.auth;

import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

/**
 * Tracko with both password login and an external auth server. The subclasses share one context.
 */
abstract class ExternalAuthHttpTestBase extends AuthHttpTestBase {

    protected static final StubAuthServer AUTH_SERVER = new StubAuthServer();

    @DynamicPropertySource
    static void useStubAuthServer(DynamicPropertyRegistry registry) {
        registry.add("auth.external.issuer", AUTH_SERVER::issuer);
        registry.add("auth.external.audience", () -> StubAuthServer.RESOURCE);
        registry.add("auth.external.client-id", () -> StubAuthServer.CLIENT_ID);
    }
}
