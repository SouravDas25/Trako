package com.trako.auth;

import org.springframework.context.annotation.Condition;
import org.springframework.context.annotation.ConditionContext;
import org.springframework.core.type.AnnotatedTypeMetadata;
import org.springframework.util.StringUtils;

/**
 * Switches for the beans that belong to only one way of logging in.
 * <p>
 * These read the same properties as {@link AuthProperties}, with the same conversion, so a value
 * such as "yes" or an empty environment variable means the same thing in both places.
 */
public final class AuthConditions {

    private AuthConditions() {
    }

    /**
     * Tracko's own password login is on (the default).
     */
    public static class LocalLoginEnabled implements Condition {
        @Override
        public boolean matches(ConditionContext context, AnnotatedTypeMetadata metadata) {
            return context.getEnvironment().getProperty("auth.local.enabled", Boolean.class, true);
        }
    }

    /**
     * An external auth server is configured.
     */
    public static class ExternalIssuerConfigured implements Condition {
        @Override
        public boolean matches(ConditionContext context, AnnotatedTypeMetadata metadata) {
            return StringUtils.hasText(context.getEnvironment().getProperty("auth.external.issuer"));
        }
    }
}
