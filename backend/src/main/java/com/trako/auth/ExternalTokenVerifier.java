package com.trako.auth;

import com.google.common.cache.CacheBuilder;
import com.nimbusds.jose.JOSEObjectType;
import com.nimbusds.jose.proc.DefaultJOSEObjectTypeVerifier;
import com.nimbusds.jose.proc.SecurityContext;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.JWTParser;
import com.trako.entities.User;
import com.trako.repositories.UserIdentityRepository;
import com.trako.repositories.UsersRepository;
import com.trako.services.ExternalUserOnboardingService;
import com.trako.services.JwtUserDetailsService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cache.Cache;
import org.springframework.cache.concurrent.ConcurrentMapCache;
import org.springframework.context.annotation.Conditional;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.core.annotation.Order;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.oauth2.core.OAuth2TokenValidator;
import org.springframework.security.oauth2.jwt.BadJwtException;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtClaimNames;
import org.springframework.security.oauth2.jwt.JwtClaimValidator;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtIssuerValidator;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.SupplierJwtDecoder;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import java.text.ParseException;
import java.time.Duration;
import java.util.Collection;
import java.util.List;
import java.util.Objects;
import java.util.Optional;

/**
 * Accepts access tokens from the configured OAuth 2.1 / OIDC auth server.
 * <p>
 * A token maps to a user through a row in {@code user_identities}. If there is none yet, this is a
 * first login, and {@link ExternalUserOnboardingService} finds or creates the user.
 * <p>
 * Runs before {@link LocalTokenVerifier}: tokens from other issuers are recognised without any
 * network call, while the local verifier would log an error for every external token it is given.
 */
@Component
@Order(1)
@Conditional(AuthConditions.ExternalIssuerConfigured.class)
public class ExternalTokenVerifier implements TokenVerifier {

    private static final Logger log = LoggerFactory.getLogger(ExternalTokenVerifier.class);

    /**
     * Requests wait on this when the keys are not cached, so it has to be short.
     */
    private static final Duration AUTH_SERVER_TIMEOUT = Duration.ofSeconds(3);

    private final String issuer;
    private final JwtDecoder jwtDecoder;
    private final UserIdentityRepository userIdentityRepository;
    private final UsersRepository usersRepository;
    private final JwtUserDetailsService jwtUserDetailsService;
    private final ExternalUserInfoClient userInfoClient;
    private final ExternalUserOnboardingService onboardingService;

    public ExternalTokenVerifier(AuthProperties authProperties,
                                 UserIdentityRepository userIdentityRepository,
                                 UsersRepository usersRepository,
                                 JwtUserDetailsService jwtUserDetailsService,
                                 ExternalUserInfoClient userInfoClient,
                                 ExternalUserOnboardingService onboardingService) {
        AuthProperties.External settings = authProperties.getExternal();
        this.issuer = settings.getIssuer();
        this.jwtDecoder = createDecoder(settings);
        this.userIdentityRepository = userIdentityRepository;
        this.usersRepository = usersRepository;
        this.jwtUserDetailsService = jwtUserDetailsService;
        this.userInfoClient = userInfoClient;
        this.onboardingService = onboardingService;
    }

    @Override
    public Optional<UserDetails> verify(String token) {
        if (!claimsConfiguredIssuer(token)) {
            return Optional.empty();
        }

        String subject;
        try {
            subject = jwtDecoder.decode(token).getSubject();
        } catch (BadJwtException e) {
            log.warn("External token rejected: {}", e.getMessage());
            return Optional.empty();
        } catch (RuntimeException e) {
            // Not a verdict on the token: discovery or the key download failed.
            log.warn("External token could not be checked, is {} reachable? {}",
                    issuer, NestedExceptionUtils.getMostSpecificCause(e).toString());
            return Optional.empty();
        }
        if (subject == null) {
            log.warn("External token rejected: it has no subject");
            return Optional.empty();
        }

        Optional<User> user = findLinkedUser(subject);
        if (user.isEmpty()) {
            user = onboard(token, subject);
        }
        return user.map(jwtUserDetailsService::toUserDetails);
    }

    private Optional<User> findLinkedUser(String subject) {
        return userIdentityRepository.findByIssuerAndSubject(issuer, subject)
                .flatMap(identity -> usersRepository.findById(identity.getUserId()));
    }

    private Optional<User> onboard(String token, String subject) {
        ExternalUserInfoClient.UserInfo userInfo;
        try {
            userInfo = userInfoClient.fetch(token);
        } catch (RestClientException e) {
            log.warn("First external login refused: no user information for subject={}: {}",
                    subject, NestedExceptionUtils.getMostSpecificCause(e).toString());
            return Optional.empty();
        }
        // OpenID Connect Core, section 5.3.2: an answer about anyone else must not be used.
        if (!subject.equals(userInfo.subject())) {
            log.warn("First external login refused: the user information is not about subject={}", subject);
            return Optional.empty();
        }
        if (userInfo.email() == null) {
            log.warn("First external login refused: no verified email address for subject={}. "
                    + "Is the client allowed to use the email scope?", subject);
            return Optional.empty();
        }
        try {
            return onboardingService.onboard(issuer, subject, userInfo.email(), userInfo.name());
        } catch (DataIntegrityViolationException e) {
            // Another request of the same first login was faster.
            return findLinkedUser(subject);
        }
    }

    /**
     * Reads the issuer without trusting it. This only decides whether the token is worth a full
     * check, so that an expired Tracko token does not cause a call to the auth server.
     */
    private boolean claimsConfiguredIssuer(String token) {
        try {
            JWTClaimsSet claims = JWTParser.parse(token).getJWTClaimsSet();
            return claims != null && issuer.equals(claims.getIssuer());
        } catch (ParseException | RuntimeException e) {
            return false;
        }
    }

    /**
     * The decoder is built on first use, so Tracko starts even when the auth server is down.
     * If that fails, the next token tries again.
     */
    private static JwtDecoder createDecoder(AuthProperties.External settings) {
        SimpleClientHttpRequestFactory requestFactory = new SimpleClientHttpRequestFactory();
        requestFactory.setConnectTimeout(AUTH_SERVER_TIMEOUT);
        requestFactory.setReadTimeout(AUTH_SERVER_TIMEOUT);
        RestTemplate restTemplate = new RestTemplate(requestFactory);

        // A key id that is not in the cache makes Nimbus fetch the keys again before the TTL ends.
        Cache jwksCache = new ConcurrentMapCache("external-auth-jwks",
                CacheBuilder.newBuilder().expireAfterWrite(settings.getJwksCacheTtl()).build().asMap(), false);

        List<OAuth2TokenValidator<Jwt>> validators = List.of(
                new JwtIssuerValidator(settings.getIssuer()),
                new JwtClaimValidator<Collection<String>>(JwtClaimNames.AUD,
                        audience -> audience != null && audience.contains(settings.getAudience())),
                // The default timestamp check accepts a token that never expires.
                new JwtClaimValidator<Object>(JwtClaimNames.EXP, Objects::nonNull));

        return new SupplierJwtDecoder(() -> {
            // The allowed algorithms come from the RSA and EC keys that the server publishes, so a
            // symmetric algorithm can never be selected. Unsigned tokens are always refused.
            NimbusJwtDecoder decoder = NimbusJwtDecoder.withIssuerLocation(settings.getIssuer())
                    .restOperations(restTemplate)
                    .cache(jwksCache)
                    .jwtProcessorCustomizer(processor -> processor.setJWSTypeVerifier(
                            // RFC 9068 access tokens use at+jwt, which Nimbus refuses by default.
                            // null keeps the Nimbus default of allowing a token without a typ.
                            new DefaultJOSEObjectTypeVerifier<SecurityContext>(
                                    JOSEObjectType.JWT,
                                    new JOSEObjectType("at+jwt"),
                                    new JOSEObjectType("application/at+jwt"),
                                    null)))
                    .build();
            decoder.setJwtValidator(JwtValidators.createDefaultWithValidators(validators));
            return decoder;
        });
    }
}
