package com.trako.auth;

import lombok.Getter;
import lombok.Setter;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.InitializingBean;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;

import java.time.Duration;
import java.util.List;

/**
 * Login settings ({@code auth.*}). See docs/external-auth.md.
 */
@Component
@ConfigurationProperties(prefix = "auth")
@Getter
public class AuthProperties implements InitializingBean {

    private static final Logger log = LoggerFactory.getLogger(AuthProperties.class);

    private final Local local = new Local();
    private final External external = new External();

    /**
     * Stops the application at startup when the settings would leave it insecure or unusable.
     */
    @Override
    public void afterPropertiesSet() {
        if (!external.configured()) {
            if (!local.isEnabled()) {
                throw new IllegalStateException(
                        "Nobody could log in: auth.local.enabled is false and auth.external.issuer is not set. "
                                + "Set AUTH_EXTERNAL_ISSUER, or set LOCAL_LOGIN_ENABLED to true."
                );
            }
            return;
        }
        if (!StringUtils.hasText(external.getAudience())) {
            throw new IllegalStateException(
                    "auth.external.issuer is set but auth.external.audience is not. Set AUTH_EXTERNAL_AUDIENCE "
                            + "to the resource value registered for Tracko on the auth server."
            );
        }
        if (!StringUtils.hasText(external.getClientId())) {
            throw new IllegalStateException(
                    "auth.external.issuer is set but auth.external.client-id is not. Set AUTH_EXTERNAL_CLIENT_ID "
                            + "to Tracko's client id on the auth server."
            );
        }
        if (external.getAudience().equals(external.getClientId())) {
            log.warn("auth.external.audience is the same as auth.external.client-id. ID tokens carry the client id "
                    + "as their audience, so they would be accepted as access tokens. Use a separate audience.");
        }
    }

    @Getter
    @Setter
    public static class Local {
        /**
         * Whether Tracko's password endpoints work and the tokens they issue are accepted.
         */
        private boolean enabled = true;
    }

    @Getter
    @Setter
    public static class External {
        /**
         * Exact issuer of the auth server. Blank means no external login.
         */
        private String issuer;

        /**
         * Value that must be in the "aud" claim. Clients request it as the RFC 8707 resource.
         */
        private String audience;

        /**
         * Client id that Tracko's own apps use on the auth server.
         */
        private String clientId;

        /**
         * Scopes that Tracko's own apps request, separated by spaces.
         */
        private String scopes = "openid email profile offline_access";

        /**
         * How long the auth server's signing keys are kept before they are fetched again.
         */
        private Duration jwksCacheTtl = Duration.ofHours(1);

        public boolean configured() {
            return StringUtils.hasText(issuer);
        }

        public List<String> scopeList() {
            return List.of(StringUtils.tokenizeToStringArray(scopes, " ,"));
        }
    }
}
