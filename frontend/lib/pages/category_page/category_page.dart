import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/Utils/ErrorUtil.dart';
import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/component/AsynLoadState.dart';
import 'package:tracko/component/CategoryDialog.dart';
import 'package:tracko/component/FLushDialog.dart';
import 'package:tracko/component/initials_avatar.dart';
import 'package:tracko/component/screen.dart';
import 'package:tracko/controllers/CategoryController.dart';
import 'package:tracko/models/category.dart';
import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';

class CategoryPage extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return _category_page();
  }
}

class _category_page extends AsyncLoadState<CategoryPage> {
  List<Category> categories = [];
  final RefreshController refreshController = RefreshController();

  @override
  void dispose() {
    refreshController.dispose();
    super.dispose();
  }

  @override
  asyncLoad() async {
    try {
      await initData();
      loadCompleteView();
    } catch (_) {
      loadFallbackView();
    }
  }

  initData() async {
    final all = await CategoryController.getAllCategories();
    categories = all.where((c) => !Category.isForTransfers(c.name)).toList();
  }

  Future<void> refresh() async {
    await initData();
    if (!mounted) return;
    setState(() {
      refreshController.refreshCompleted();
    });
  }

  void deleteDialog(int id) async {
    try {
      await CategoryController.deleteCategory(id);
      if (mounted) {
        FlushDialog.flash(context, "Success", "Category Deleted.");
      }
    } catch (e) {
      if (mounted) FlushDialog.flash(context, "Error", ErrorUtil.message(e));
    }
    setState(() {
      initData();
    });
  }

  AppBar _titleBar() => AppBar(title: Text("Categories"), centerTitle: true);

  @override
  Widget loadingWidget(BuildContext context) =>
      Scaffold(appBar: _titleBar(), body: super.loadingWidget(context));

  @override
  Widget completeWidget(BuildContext context) {
    return Scaffold(
      appBar: _titleBar(),
      body: SmartRefresher(
        controller: refreshController,
        enablePullDown: true,
        enablePullUp: false,
        onRefresh: () async {
          await refresh();
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemBuilder: (context, i) {
            return Slidable(
              // delegate: new SlidableScrollDelegate(), // Removed in flutter_slidable 3.x
              child: Card(
                margin: EdgeInsets.all(2),
                child: ListTile(
                  contentPadding: EdgeInsets.all(8),
                  leading:
                      InitialsAvatar(categories[i].name, size: 40, isMuted: true),
                  title: Text(
                    categories[i].name,
                    style: WidgetUtil.defaultTextStyle(),
                  ),
                  subtitle: Text(
                    (categories[i].categoryType).toUpperCase() == 'INCOME'
                        ? 'Income'
                        : 'Expense',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey[600],
                    ),
                  ),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (_) => CategoryDialog(
                        category: categories[i],
                        categoryType: categories[i].categoryType,
                        callback: () {
                          setState(() {
                            initData();
                          });
                        },
                      ),
                    );
                  },
                  trailing: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Icon(
                      Icons.edit,
                      size: 30,
                      color: Colors.blueAccent,
                    ),
                  ),
                ),
              ),
              // TODO: Reimplement with SlidableAction for flutter_slidable 3.x
              endActionPane: ActionPane(
                motion: ScrollMotion(),
                children: [
                  SlidableAction(
                    onPressed: (context) {
                      deleteDialog(categories[i].id ?? 0);
                    },
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                    icon: Icons.delete,
                    label: 'Delete',
                  ),
                ],
              ),
            );
          },
          itemCount: categories.length,
        ),
      ),
      floatingActionButton: FloatingActionButton(
          child: Icon(Icons.add),
          onPressed: () {
            showDialog(
              context: context,
              builder: (_) => CategoryDialog(
                callback: () {
                  setState(() {
                    initData();
                  });
                },
              ),
            );
          }),
    );
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return Screen(
      titleName: "Categories",
      body: LoadErrorView(
          message: 'Could not load your categories.', onRetry: retryLoad),
    );
  }
}
