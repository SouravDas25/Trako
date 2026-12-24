package com.trako.services;

import com.trako.entities.User;
import com.trako.entities.UserIdentity;
import com.trako.repositories.UserIdentityRepository;
import com.trako.repositories.UsersRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

/**
 * Gives someone who logs in through the external auth server for the first time a Tracko user: the
 * existing one with the same email address, or else a new one.
 * <p>
 * The email address is only used this once. From then on the login is found by issuer and subject,
 * the only identifier that OpenID Connect promises to be unique and never reassigned.
 */
@Service
public class ExternalUserOnboardingService {

    private static final Logger log = LoggerFactory.getLogger(ExternalUserOnboardingService.class);

    private final UsersRepository usersRepository;
    private final UserIdentityRepository userIdentityRepository;

    public ExternalUserOnboardingService(UsersRepository usersRepository,
                                         UserIdentityRepository userIdentityRepository) {
        this.usersRepository = usersRepository;
        this.userIdentityRepository = userIdentityRepository;
    }

    /**
     * @param verifiedEmail an address that the auth server has verified
     * @return empty when the address does not lead to exactly one user who can be linked
     * @throws org.springframework.dao.DataIntegrityViolationException when another request was faster
     */
    @Transactional
    public Optional<User> onboard(String issuer, String subject, String verifiedEmail, String name) {
        List<User> matches = usersRepository.findByEmailIgnoreCase(verifiedEmail);
        if (matches.size() > 1) {
            log.warn("First external login refused: several users have the email address of subject={}", subject);
            return Optional.empty();
        }

        User user;
        if (matches.isEmpty()) {
            user = create(verifiedEmail, name);
        } else {
            user = matches.get(0);
            if (isLinked(issuer, subject, user)) {
                return Optional.of(user); // by another request of the same first login
            }
            // The address may have been given to someone else since the first login was linked.
            if (userIdentityRepository.existsByIssuerAndUserId(issuer, user.getId())) {
                log.warn("First external login refused: user {} is already linked to another login than subject={}",
                        user.getId(), subject);
                return Optional.empty();
            }
        }

        UserIdentity identity = new UserIdentity();
        identity.setIssuer(issuer);
        identity.setSubject(subject);
        identity.setUserId(user.getId());
        userIdentityRepository.saveAndFlush(identity);
        log.info("First external login: subject={} is now linked to {} user {}",
                subject, matches.isEmpty() ? "new" : "existing", user.getId());
        return Optional.of(user);
    }

    private boolean isLinked(String issuer, String subject, User user) {
        return userIdentityRepository.findByIssuerAndSubject(issuer, subject)
                .filter(identity -> identity.getUserId().equals(user.getId()))
                .isPresent();
    }

    /**
     * The user has no password and no phone number, so password login is not possible.
     */
    private User create(String email, String name) {
        User user = new User();
        user.setEmail(email);
        user.setName(name == null ? email : name);
        user.setIsShadow(0);
        user.setIsAdmin(0);
        return usersRepository.saveAndFlush(user);
    }
}
