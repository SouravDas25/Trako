package com.trako.integration.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.nimbusds.jose.JOSEException;
import com.nimbusds.jose.JOSEObjectType;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.JWSSigner;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jose.jwk.JWK;
import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jose.jwk.KeyUse;
import com.nimbusds.jose.jwk.RSAKey;
import com.nimbusds.jose.jwk.gen.RSAKeyGenerator;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.io.UncheckedIOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Stands in for the external auth server: serves OIDC discovery and the signing keys over HTTP, and
 * signs tokens shaped like the real server's. It runs until the test JVM exits.
 */
final class StubAuthServer {

    static final String CLIENT_ID = "3f0c1c52-tracko-client";
    static final String RESOURCE = "https://tracko.test/api";
    /**
     * The real server puts this in the tokens of every application, so it must never be enough.
     */
    static final String SHARED_AUDIENCE = "auth.test";

    private static final String TENANT_PATH = "/tenant.test";

    private final HttpServer server;
    private volatile List<RSAKey> keys = List.of(newKey(UUID.randomUUID().toString()));
    private volatile boolean online = true;
    /**
     * Answers of the userinfo endpoint, by access token.
     */
    private final Map<String, Map<String, Object>> userInfo = new ConcurrentHashMap<>();

    StubAuthServer() {
        try {
            server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
        server.createContext(TENANT_PATH + "/.well-known/openid-configuration", exchange -> respond(exchange,
                new ObjectMapper().writeValueAsString(Map.of(
                        "issuer", issuer(),
                        "jwks_uri", issuer() + "/.well-known/jwks.json",
                        "userinfo_endpoint", issuer() + "/userinfo"))));
        server.createContext(TENANT_PATH + "/userinfo", exchange -> {
            String header = exchange.getRequestHeaders().getFirst("Authorization");
            Map<String, Object> claims = header == null ? null : userInfo.get(header.replaceFirst("^Bearer ", ""));
            if (claims == null) {
                exchange.sendResponseHeaders(401, -1);
                exchange.close();
                return;
            }
            respond(exchange, new ObjectMapper().writeValueAsString(claims));
        });
        server.createContext(TENANT_PATH + "/.well-known/jwks.json", exchange -> respond(exchange,
                new JWKSet(new ArrayList<JWK>(keys)).toString(true)));
        server.start();
    }

    String issuer() {
        return "http://127.0.0.1:" + server.getAddress().getPort() + TENANT_PATH;
    }

    /**
     * While offline, every request ends with a dropped connection.
     */
    void setOnline(boolean online) {
        this.online = online;
    }

    /**
     * The new key signs immediately, and the old one stays published for now.
     */
    void rotateKey() {
        List<RSAKey> rotated = new ArrayList<>();
        rotated.add(newKey(UUID.randomUUID().toString()));
        rotated.addAll(keys);
        keys = List.copyOf(rotated);
    }

    JWTClaimsSet.Builder accessTokenClaims(String subject) {
        Instant now = Instant.now();
        return new JWTClaimsSet.Builder()
                .issuer(issuer())
                .subject(subject)
                .audience(List.of(RESOURCE, SHARED_AUDIENCE))
                .issueTime(Date.from(now))
                .notBeforeTime(Date.from(now))
                .expirationTime(Date.from(now.plusSeconds(600)))
                .jwtID(UUID.randomUUID().toString())
                .claim("scope", "openid email profile offline_access")
                .claim("client_id", CLIENT_ID);
    }

    String accessToken(String subject) {
        return sign(accessTokenClaims(subject).build());
    }

    /**
     * An access token whose user the userinfo endpoint describes with these claims.
     */
    String accessTokenWithUserInfo(String subject, Map<String, Object> claims) {
        String token = accessToken(subject);
        userInfo.put(token, claims);
        return token;
    }

    String sign(JWTClaimsSet claims) {
        return sign(claims, "JWT");
    }

    String sign(JWTClaimsSet claims, String typ) {
        return sign(claims, JWSAlgorithm.RS256, typ, rsaSigner(keys.get(0)));
    }

    /**
     * Names the current key in the header, but signs with a different one.
     */
    String signWithForeignKey(JWTClaimsSet claims) {
        return sign(claims, JWSAlgorithm.RS256, "JWT", rsaSigner(newKey(keys.get(0).getKeyID())));
    }

    /**
     * The classic algorithm confusion attack: the public key, which anyone can download, is used as
     * the shared secret of a symmetric signature.
     */
    String signWithPublicKeyAsSecret(JWTClaimsSet claims) {
        try {
            byte[] publicKey = keys.get(0).toRSAPublicKey().getEncoded();
            return sign(claims, JWSAlgorithm.HS256, "JWT", new MACSigner(publicKey));
        } catch (JOSEException e) {
            throw new IllegalStateException(e);
        }
    }

    private String sign(JWTClaimsSet claims, JWSAlgorithm algorithm, String typ, JWSSigner signer) {
        try {
            JWSHeader header = new JWSHeader.Builder(algorithm)
                    .type(new JOSEObjectType(typ))
                    .keyID(keys.get(0).getKeyID())
                    .build();
            SignedJWT jwt = new SignedJWT(header, claims);
            jwt.sign(signer);
            return jwt.serialize();
        } catch (JOSEException e) {
            throw new IllegalStateException(e);
        }
    }

    private static JWSSigner rsaSigner(RSAKey key) {
        try {
            return new RSASSASigner(key);
        } catch (JOSEException e) {
            throw new IllegalStateException(e);
        }
    }

    private static RSAKey newKey(String keyId) {
        try {
            return new RSAKeyGenerator(2048)
                    .keyUse(KeyUse.SIGNATURE)
                    .algorithm(JWSAlgorithm.RS256)
                    .keyID(keyId)
                    .generate();
        } catch (JOSEException e) {
            throw new IllegalStateException(e);
        }
    }

    private void respond(HttpExchange exchange, String json) throws IOException {
        if (!online) {
            exchange.close();
            return;
        }
        byte[] body = json.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(200, body.length);
        try (OutputStream out = exchange.getResponseBody()) {
            out.write(body);
        }
    }
}
