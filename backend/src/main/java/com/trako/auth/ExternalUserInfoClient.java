package com.trako.auth;

import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.context.annotation.Conditional;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;

import java.time.Duration;

/**
 * Asks the external auth server who a user is (OpenID Connect Core, section 5.3).
 * <p>
 * Only the first login of a user needs this. After that the subject in the token is enough.
 */
@Component
@Conditional(AuthConditions.ExternalIssuerConfigured.class)
public class ExternalUserInfoClient {

    private static final Duration TIMEOUT = Duration.ofSeconds(3);

    private final String issuer;
    private final RestTemplate restTemplate;

    public ExternalUserInfoClient(AuthProperties authProperties) {
        this.issuer = authProperties.getExternal().getIssuer();
        SimpleClientHttpRequestFactory requestFactory = new SimpleClientHttpRequestFactory();
        requestFactory.setConnectTimeout(TIMEOUT);
        requestFactory.setReadTimeout(TIMEOUT);
        this.restTemplate = new RestTemplate(requestFactory);
    }

    /**
     * @param email null unless the auth server says that the address is verified
     */
    public record UserInfo(String subject, String email, String name) {
    }

    /**
     * @param accessToken a token that has already been verified
     * @throws RestClientException when the auth server refuses or does not give a usable answer
     */
    public UserInfo fetch(String accessToken) {
        String base = issuer.endsWith("/") ? issuer.substring(0, issuer.length() - 1) : issuer;
        JsonNode discovery = restTemplate.getForObject(base + "/.well-known/openid-configuration", JsonNode.class);
        String endpoint = text(discovery, "userinfo_endpoint");
        if (endpoint == null || !issuer.equals(text(discovery, "issuer"))) {
            throw new RestClientException("The auth server does not publish a userinfo endpoint for this issuer");
        }

        HttpHeaders headers = new HttpHeaders();
        headers.setBearerAuth(accessToken);
        JsonNode claims = restTemplate.exchange(endpoint, HttpMethod.GET, new HttpEntity<>(headers), JsonNode.class)
                .getBody();
        boolean verified = claims != null && claims.path("email_verified").asBoolean(false);
        return new UserInfo(text(claims, "sub"), verified ? text(claims, "email") : null, text(claims, "name"));
    }

    private static String text(JsonNode node, String field) {
        String value = node == null ? null : node.path(field).asText(null);
        return StringUtils.hasText(value) ? value.trim() : null;
    }
}
