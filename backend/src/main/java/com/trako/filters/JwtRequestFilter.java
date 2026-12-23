package com.trako.filters;

import com.trako.auth.TokenVerifier;
import com.trako.services.UserService;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.checkerframework.checker.nullness.qual.NonNull;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.authentication.AnonymousAuthenticationToken;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.web.authentication.WebAuthenticationDetailsSource;
import org.springframework.stereotype.Component;
import org.springframework.util.AntPathMatcher;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.List;
import java.util.Optional;

/**
 * JWT Authentication Filter that processes incoming HTTP requests to validate JWT tokens.
 * <p>
 * This filter intercepts every request (except OPTIONS pre-flight requests) to:
 * 1. Extract JWT token from Authorization header (Bearer format)
 * 2. Ask each active {@link TokenVerifier} which user the token belongs to
 * 3. Authenticate that user in the Spring Security context
 * 4. Reject unauthenticated requests to protected endpoints with HTTP 401
 * <p>
 * Whitelisted public endpoints (login, health, Swagger UI, H2 console) are allowed
 * without authentication. All other endpoints require a valid JWT token.
 *
 * @author Tracko Team
 * @since 1.0
 */
@Component
public class JwtRequestFilter extends OncePerRequestFilter {

    private static final String[] WHITE_LIST_API = {
            "/api/oauth/token",
            "/api/login",
            "/api/auth/config",
            "/api/health",
            "/h2-console/**",
            "/v3/api-docs/**",
            "/swagger-ui.html",
            "/swagger-ui/**"
    };

    private final AntPathMatcher pathMatcher = new AntPathMatcher();

    /**
     * Active token verifiers, in the order they are tried. Optional, so that a setup without any
     * fails with the message from {@link com.trako.auth.AuthProperties} instead of a missing bean.
     */
    @Autowired(required = false)
    private List<TokenVerifier> tokenVerifiers = List.of();

    /**
     * User service for user-related operations (currently unused but kept for future functionality)
     */
    @Autowired
    private UserService userService;

    /**
     * Determines whether the filter should be skipped for certain requests.
     * <p>
     * This method skips JWT validation for OPTIONS requests to support CORS pre-flight
     * requests, which don't contain authentication headers and should be allowed
     * to proceed without authentication.
     *
     * @param request The current HTTP request
     * @return true if the filter should be skipped (OPTIONS requests), false otherwise
     */
    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        return "OPTIONS".equalsIgnoreCase(request.getMethod());
    }

    private boolean isWhitelisted(String requestUri) {
        for (String pattern : WHITE_LIST_API) {
            if (pathMatcher.match(pattern, requestUri)) {
                return true;
            }
        }
        return false;
    }

    private void proceedOrReject(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if ((auth == null || auth instanceof AnonymousAuthenticationToken)
                && !isWhitelisted(request.getRequestURI())) {
            logger.warn("JwtRequestFilter: No valid authentication for protected endpoint " + request.getMethod() + " " + request.getRequestURI());
            response.sendError(HttpServletResponse.SC_UNAUTHORIZED, "Unauthorized");
            return;
        }
        chain.doFilter(request, response);
    }

    private Optional<UserDetails> verify(String jwtToken) {
        for (TokenVerifier verifier : tokenVerifiers) {
            Optional<UserDetails> user = verifier.verify(jwtToken);
            if (user.isPresent()) {
                return user;
            }
        }
        return Optional.empty();
    }

    /**
     * Core filter method that processes each incoming HTTP request for JWT authentication.
     * <p>
     * This method implements the JWT authentication flow:
     * 1. Extracts JWT token from Authorization header (Bearer format)
     * 2. Validates the token and loads its user through the active verifiers
     * 3. Sets authentication in Spring Security context if valid
     * 4. Rejects unauthenticated requests to protected endpoints with HTTP 401
     * <p>
     * Whitelisted endpoints (login, health, Swagger, H2 console) are allowed
     * without authentication. All other endpoints require a valid JWT token.
     *
     * @param httpServletRequest  The incoming HTTP request
     * @param httpServletResponse The HTTP response
     * @param filterChain         The filter chain to continue processing
     * @throws ServletException If servlet processing fails
     * @throws IOException      If I/O operations fail
     */
    @Override
    protected void doFilterInternal(HttpServletRequest httpServletRequest, @NonNull HttpServletResponse httpServletResponse, @NonNull FilterChain filterChain) throws ServletException, IOException {

        logger.info("JwtRequestFilter: Processing request " + httpServletRequest.getMethod() + " " + httpServletRequest.getRequestURI());

        try {
            // Extract Authorization header containing the JWT token
            final String requestTokenHeader = httpServletRequest.getHeader("Authorization");

            String jwtToken = null;

            // JWT Token is expected in the format "Bearer <token>"
            // Remove "Bearer " prefix to get the actual token
            if (requestTokenHeader != null && requestTokenHeader.startsWith("Bearer ")) {
                jwtToken = requestTokenHeader.substring(7);
                // Validate that the token is not empty after extracting
                if (jwtToken.isBlank()) {
                    logger.warn("JwtRequestFilter: Token is blank");
                    filterChain.doFilter(httpServletRequest, httpServletResponse);
                    return;
                }
            } else {
                logger.info("JwtRequestFilter: No Bearer token found in Authorization header");
            }

            // Validate token and set authentication if user is not already authenticated
            // Only proceed if we have a token and either:
            // - No authentication exists in security context, OR
            // - Current authentication is anonymous (not logged in)
            if (jwtToken != null && (SecurityContextHolder.getContext().getAuthentication() == null
                    || SecurityContextHolder.getContext().getAuthentication() instanceof AnonymousAuthenticationToken)) {

                Optional<UserDetails> verifiedUser = verify(jwtToken);
                if (verifiedUser.isPresent()) {
                    UserDetails userDetails = verifiedUser.get();
                    logger.info("JwtRequestFilter: Token is valid for user: " + userDetails.getUsername() + ". Setting authentication.");

                    // Create authentication token with user details and authorities
                    UsernamePasswordAuthenticationToken usernamePasswordAuthenticationToken = new UsernamePasswordAuthenticationToken(
                            userDetails, null, userDetails.getAuthorities());

                    // Set authentication details including request information
                    usernamePasswordAuthenticationToken
                            .setDetails(new WebAuthenticationDetailsSource().buildDetails(httpServletRequest));

                    // Set the authentication in Spring Security context
                    // This marks the user as authenticated for the current request
                    SecurityContextHolder.getContext().setAuthentication(usernamePasswordAuthenticationToken);
                } else {
                    logger.warn("JwtRequestFilter: No verifier accepted the token");
                }
            } else {
                // Log if user is already authenticated (useful for debugging)
                if (jwtToken != null) {
                    logger.info("JwtRequestFilter: SecurityContext already has authentication: " + SecurityContextHolder.getContext().getAuthentication());
                }
            }

            // Continue with the filter chain via proceedOrReject which blocks
            // unauthenticated requests to protected endpoints
            proceedOrReject(httpServletRequest, httpServletResponse, filterChain);
        } catch (Exception e) {
            // Catch any unexpected errors to prevent the filter from breaking the request processing
            logger.error("Unexpected error in JwtRequestFilter", e);
            proceedOrReject(httpServletRequest, httpServletResponse, filterChain);
        }
    }
}
