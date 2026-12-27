class CategoryIsUsedByTransactionExceptions implements Exception {
  CategoryIsUsedByTransactionExceptions();

  @override
  String toString() {
    return "Category is used by transaction.";
  }
}
