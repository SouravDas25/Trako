package com.trako.auth;

import org.springframework.security.core.userdetails.UserDetails;

import java.util.Optional;

/**
 * Turns a bearer token into the Tracko user it belongs to.
 * <p>
 * {@link com.trako.filters.JwtRequestFilter} asks each active verifier in turn. Everything after
 * the filter only sees the returned {@link UserDetails}, so it does not matter who issued the token.
 */
public interface TokenVerifier {

    /**
     * @param token the raw token, without the "Bearer " prefix
     * @return the user, or empty when the token is invalid, expired or not meant for this verifier
     */
    Optional<UserDetails> verify(String token);
}
