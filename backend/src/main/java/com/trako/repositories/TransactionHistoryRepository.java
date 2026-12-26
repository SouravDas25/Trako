package com.trako.repositories;

import com.trako.entities.TransactionHistory;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface TransactionHistoryRepository extends JpaRepository<TransactionHistory, Long> {

    /** A single transaction's change timeline, the most recent first. */
    List<TransactionHistory> findByUserIdAndTransactionIdOrderByChangedAtDesc(String userId, Long transactionId);

    /** A single transaction's change timeline filtered to one operation (e.g. DELETE for deletions). */
    List<TransactionHistory> findByUserIdAndTransactionIdAndOperationOrderByChangedAtDesc(String userId, Long transactionId, String operation);

    /** The oldest entry of a transaction that is one of the given operations. */
    Optional<TransactionHistory> findFirstByUserIdAndTransactionIdAndOperationInOrderById(String userId, Long transactionId, List<String> operations);

    /** A page of the user's full change history across all transactions (ordering supplied by the Pageable). */
    Page<TransactionHistory> findByUserId(String userId, Pageable pageable);

    /** A page of the user's history filtered to one operation. */
    Page<TransactionHistory> findByUserIdAndOperation(String userId, String operation, Pageable pageable);

    /**
     * The recycle bin: the last DELETE entry of each transaction that has not been restored. Both
     * halves of a transfer are deleted together, whichever of them the entry is about.
     */
    @Query("SELECT h FROM TransactionHistory h WHERE h.userId = :userId AND h.operation = 'DELETE' " +
            "AND NOT EXISTS (SELECT t.id FROM Transaction t WHERE t.id = h.transactionId) " +
            "AND NOT EXISTS (SELECT later.id FROM TransactionHistory later " +
            "WHERE later.userId = h.userId AND later.operation = 'DELETE' AND later.id > h.id " +
            "AND (later.transactionId = h.transactionId OR later.transactionId = h.linkedTransactionId))")
    Page<TransactionHistory> findDeleted(@Param("userId") String userId, Pageable pageable);

    /** A history entry scoped to its owner — the basis for revert ownership checks. */
    Optional<TransactionHistory> findByIdAndUserId(Long id, String userId);

    @Modifying
    @Query("DELETE FROM TransactionHistory h WHERE h.userId = :userId")
    void deleteByUserId(@Param("userId") String userId);
}
