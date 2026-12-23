package com.trako.auth;

import com.trako.services.JwtUserDetailsService;
import com.trako.util.JwtTokenUtil;
import io.jsonwebtoken.ExpiredJwtException;
import io.jsonwebtoken.JwtException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Conditional;
import org.springframework.core.annotation.Order;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.stereotype.Component;

import java.util.Optional;

/**
 * Accepts the tokens that Tracko issues itself after a password login.
 */
@Component
@Order(2)
@Conditional(AuthConditions.LocalLoginEnabled.class)
public class LocalTokenVerifier implements TokenVerifier {

    private static final Logger log = LoggerFactory.getLogger(LocalTokenVerifier.class);

    private final JwtTokenUtil jwtTokenUtil;
    private final JwtUserDetailsService jwtUserDetailsService;

    public LocalTokenVerifier(JwtTokenUtil jwtTokenUtil, JwtUserDetailsService jwtUserDetailsService) {
        this.jwtTokenUtil = jwtTokenUtil;
        this.jwtUserDetailsService = jwtUserDetailsService;
    }

    @Override
    public Optional<UserDetails> verify(String token) {
        try {
            String username = jwtTokenUtil.getUserNameFromToken(token);
            if (username == null) {
                return Optional.empty();
            }
            UserDetails user = jwtUserDetailsService.loadUserByUsername(username);
            if (jwtTokenUtil.validateToken(token, user)) {
                return Optional.of(user);
            }
            log.warn("Token validation failed for user: {}", username);
        } catch (ExpiredJwtException e) {
            log.warn("JWT Token has expired", e);
        } catch (UsernameNotFoundException e) {
            log.warn("The user named in the JWT Token does not exist");
        } catch (JwtException | IllegalArgumentException e) {
            // Also reached by an external token that its own verifier refused and already explained.
            log.warn("Not a valid Tracko token: {}", e.getClass().getSimpleName());
        }
        return Optional.empty();
    }
}
