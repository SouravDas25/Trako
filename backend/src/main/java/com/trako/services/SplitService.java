package com.trako.services;

import com.trako.entities.Split;
import com.trako.repositories.SplitRepository;
import jakarta.transaction.Transactional;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Optional;

@Service
public class SplitService {

    @Autowired
    private SplitRepository splitRepository;

    public List<Split> findAll() {
        return splitRepository.findAll();
    }

    public Optional<Split> findById(Long id) {
        return splitRepository.findById(id);
    }

    public List<Split> findByTransactionId(Long transactionId) {
        return splitRepository.findByTransactionId(transactionId);
    }

    public List<Split> findByUserId(String userId) {
        return splitRepository.findByUserId(userId);
    }

    public List<Split> findUnsettledByUserId(String userId) {
        return splitRepository.findByUserIdAndIsSettled(userId, 0);
    }

    public List<Split> findByContactId(Long contactId) {
        return splitRepository.findByContactId(contactId);
    }

    public List<Split> findUnsettledByContactId(Long contactId) {
        return splitRepository.findByContactIdAndIsSettled(contactId, 0);
    }

    public Split save(Split split) {
        return splitRepository.save(split);
    }

    /**
     * Gives everyone who pays by weight their part of the new amount of a transaction. Whoever has paid back, or owes a
     * fixed amount, keeps theirs. The app compares those with its own after it has saved the transaction.
     *
     * @param amount in the base currency, like the splits
     */
    @Transactional
    public void adjustToAmount(Long transactionId, double amount) {
        for (Split split : splitRepository.findByTransactionId(transactionId)) {
            boolean isSettled = Integer.valueOf(1).equals(split.getIsSettled());
            if (!isSettled && split.getWeight() != null && split.getTotalWeight() != null) {
                split.setAmount(amount * split.getWeight() / split.getTotalWeight());
                splitRepository.save(split);
            }
        }
    }

    @Transactional
    public void settleSplit(Long splitId) {
        splitRepository.settleSplit(splitId);
    }

    @Transactional
    public void unsettleSplit(Long splitId) {
        splitRepository.unsettleSplit(splitId);
    }

    public void delete(Long id) {
        splitRepository.deleteById(id);
    }
}
