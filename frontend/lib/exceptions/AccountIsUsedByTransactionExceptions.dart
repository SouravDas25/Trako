class AccountIsUsedByTransactionExceptions implements Exception {
  AccountIsUsedByTransactionExceptions();

  @override
  String toString() {
    return "Account is used by transaction(s).";
  }
}
