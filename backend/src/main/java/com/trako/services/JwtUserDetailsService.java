package com.trako.services;

import com.trako.repositories.UsersRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.List;

@Service
public class JwtUserDetailsService implements UserDetailsService {

    @Autowired
    UsersRepository usersRepository;

    @Override
    public UserDetails loadUserByUsername(String phoneNo) throws UsernameNotFoundException {
        com.trako.entities.User u = usersRepository.findByPhoneNo(phoneNo);
        if (u == null) {
            u = usersRepository.findByEmail(phoneNo);
        }
        if (u == null) {
            throw new UsernameNotFoundException("User not found in DB.");
        }
        return toUserDetails(u);
    }

    /**
     * Builds the principal that the rest of the application expects for this user.
     */
    public UserDetails toUserDetails(com.trako.entities.User u) {
        List<SimpleGrantedAuthority> authorities = new ArrayList<>();
        if (u.isAdmin()) {
            authorities.add(new SimpleGrantedAuthority("ROLE_ADMIN"));
        }

        String username = u.getPhoneNo();
        if (username == null || username.isEmpty()) {
            username = u.getEmail();
        }
        if (username == null || username.isEmpty()) {
            // Should not happen ideally if DB is consistent, but prevent crash
            username = "UNKNOWN";
        }

        String password = u.getPassword();
        if (password == null) {
            password = ""; // Empty password prevents null pointer in User constructor but fails auth
        }

        return new User(username, password, authorities);
    }
}