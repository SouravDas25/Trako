package com.trako.models.request;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.Getter;
import lombok.Setter;

@Getter
@Setter
public class UserIdentityRequest {
    /**
     * The "sub" claim of the user on the external auth server.
     */
    @NotBlank
    @Size(max = 255)
    private String subject;
}
