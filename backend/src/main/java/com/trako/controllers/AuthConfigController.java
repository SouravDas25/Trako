package com.trako.controllers;

import com.trako.auth.AuthProperties;
import com.trako.models.responses.AuthConfigResponse;
import com.trako.util.Response;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.media.Content;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import io.swagger.v3.oas.annotations.security.SecurityRequirements;
import io.swagger.v3.oas.annotations.tags.Tag;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Tells clients which ways of logging in this server offers. Public, because clients need it before
 * they have a token; it contains nothing secret.
 */
@Tag(name = "Authentication", description = "Obtain a JWT token")
@RestController
public class AuthConfigController {

    private final AuthProperties authProperties;

    public AuthConfigController(AuthProperties authProperties) {
        this.authProperties = authProperties;
    }

    @Operation(summary = "Get the available login methods")
    @ApiResponse(responseCode = "200", content = @Content(schema = @Schema(implementation = AuthConfigResponse.class)))
    @SecurityRequirements
    @GetMapping("/api/auth/config")
    public ResponseEntity<?> authConfig() {
        AuthProperties.External external = authProperties.getExternal();
        AuthConfigResponse.ExternalAuthServer server = null;
        if (external.configured()) {
            server = new AuthConfigResponse.ExternalAuthServer(
                    external.getIssuer(), external.getClientId(), external.getAudience(), external.scopeList());
        }
        return Response.ok(new AuthConfigResponse(authProperties.getLocal().isEnabled(), server));
    }
}
