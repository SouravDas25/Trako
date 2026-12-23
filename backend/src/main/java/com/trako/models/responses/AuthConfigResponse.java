package com.trako.models.responses;

import io.swagger.v3.oas.annotations.media.Schema;

import java.util.List;

@Schema(description = "How a client can log in")
public record AuthConfigResponse(
        @Schema(description = "Whether POST /api/login and POST /api/oauth/token work")
        boolean localLoginEnabled,
        @Schema(description = "External auth server, or null when none is configured")
        ExternalAuthServer external) {

    public record ExternalAuthServer(
            String issuer,
            String clientId,
            @Schema(description = "Value to send as the RFC 8707 resource parameter")
            String resource,
            List<String> scopes) {
    }
}
