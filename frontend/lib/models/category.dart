import 'dart:async';

import 'package:tracko/models/transaction.dart';
import 'package:tracko/models/user.dart';

class Category {
  int? id;
  String name = '';
  int? userId;
  String categoryType = 'EXPENSE';
  List<Transaction> transactions = [];

  Category();

  Category.make(this.id, this.name, this.userId);

  /// Whether [name] is that of the internal category for transfers, which is not
  /// for the user to pick. The backend finds it by exactly this name.
  static bool isForTransfers(String name) => name == 'TRANSFER';

  @override
  String toString() {
    return 'Category{id: $id, name: $name, userId: $userId, categoryType: $categoryType, transactions: $transactions}';
  }

  static int defaultCategoryId() {
    return 1;
  }
}
