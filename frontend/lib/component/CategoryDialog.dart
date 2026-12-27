import 'package:tracko/models/category.dart';
import 'package:tracko/repositories/category_repository.dart';
import 'package:flutter/material.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/component/app_dropdown.dart';

// ignore: must_be_immutable
class CategoryDialog extends StatelessWidget {
  final TextEditingController _controller = TextEditingController();
  String name = '';
  Function callback;
  bool isEdit = false;
  Category? category;
  final String? categoryType;
  String _selectedCategoryType = 'EXPENSE';

  CategoryDialog({required this.callback, this.category, this.categoryType}) {
    if (category != null) {
      _controller.text = category?.name ?? '';
      isEdit = true;
    } else {
      category = Category();
    }

    _selectedCategoryType =
        (categoryType != null && categoryType!.trim().isNotEmpty)
            ? categoryType!.trim().toUpperCase()
            : ((category?.categoryType ?? 'EXPENSE').trim().toUpperCase());
  }

  upsertCategory() async {
    name = _controller.text;
    if (name.trim().isEmpty) {
      return;
    }
    Category category = this.category ?? Category();
    category.name = name;
    category.categoryType = _selectedCategoryType.trim().toUpperCase();

    final repo = sl<CategoryRepository>();
    if (category.id == null) {
      final created =
          await repo.create(category.name, categoryType: category.categoryType);
      category.id = created.id;
    } else {
      await repo.update(category.id!, category.name,
          categoryType: category.categoryType);
    }
    callback();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(isEdit ? "Update Category" : "Add Category"),
      content: StatefulBuilder(
        builder: (context, setState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _controller,
                decoration: InputDecoration(
                  hintText: 'Name',
                ),
              ),
              SizedBox(height: 12),
              AppFormDropdown<String>(
                value: _selectedCategoryType,
                items: const ['EXPENSE', 'INCOME'],
                labelBuilder: (v) => v == 'EXPENSE' ? 'Expense' : 'Income',
                label: 'Type',
                filled: false,
                onChanged: (val) {
                  if (val == null) return;
                  setState(() {
                    _selectedCategoryType = val;
                  });
                },
              ),
            ],
          );
        },
      ),
      actions: <Widget>[
        ElevatedButton(
          onPressed: () {
            Navigator.pop(context);
          },
          // textColor: Colors.white, // Use style instead
          child: Text("Cancel"),
        ),
        ElevatedButton(
          onPressed: () {
            upsertCategory();
            Navigator.pop(context);
          },
          // textColor: Colors.white, // Use style instead
          child: Text(isEdit ? "Update" : "Add"),
        )
      ],
    );
  }
}
