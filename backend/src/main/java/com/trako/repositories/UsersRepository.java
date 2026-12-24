package com.trako.repositories;

import com.trako.entities.User;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.JpaSpecificationExecutor;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface UsersRepository extends JpaRepository<User, String>, JpaSpecificationExecutor<User> {
    User findByPhoneNo(String phoneNumber);

    User findByEmail(String email);

    List<User> findByEmailIgnoreCase(String email);
}