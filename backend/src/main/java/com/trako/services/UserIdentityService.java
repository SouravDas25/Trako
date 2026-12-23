package com.trako.services;

import com.trako.auth.AuthProperties;
import com.trako.entities.UserIdentity;
import com.trako.repositories.UserIdentityRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;

/**
 * Links logins on the external auth server to Tracko users.
 */
@Service
public class UserIdentityService {

    private final AuthProperties authProperties;
    private final UserIdentityRepository userIdentityRepository;

    public UserIdentityService(AuthProperties authProperties, UserIdentityRepository userIdentityRepository) {
        this.authProperties = authProperties;
        this.userIdentityRepository = userIdentityRepository;
    }

    public boolean isExternalLoginConfigured() {
        return authProperties.getExternal().configured();
    }

    /**
     * Links a subject of the configured auth server to a user. Linking the same pair again is fine.
     *
     * @return false when the subject is already linked to a different user
     */
    public boolean link(String userId, String subject) {
        String issuer = authProperties.getExternal().getIssuer();
        UserIdentity identity = userIdentityRepository.findByIssuerAndSubject(issuer, subject)
                .orElseGet(() -> create(issuer, subject, userId));
        return identity.getUserId().equals(userId);
    }

    private UserIdentity create(String issuer, String subject, String userId) {
        UserIdentity identity = new UserIdentity();
        identity.setIssuer(issuer);
        identity.setSubject(subject);
        identity.setUserId(userId);
        try {
            return userIdentityRepository.save(identity);
        } catch (DataIntegrityViolationException e) {
            // Another request linked the same subject between the lookup and the insert.
            return userIdentityRepository.findByIssuerAndSubject(issuer, subject).orElseThrow(() -> e);
        }
    }
}
