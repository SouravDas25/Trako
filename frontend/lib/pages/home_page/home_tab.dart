import 'package:tracko/Utils/WidgetUtil.dart';
import 'package:tracko/pages/budget_page/budget_page.dart';
import 'package:tracko/pages/settings_page/settings_page.dart';
import 'package:tracko/pages/stats_page/stats_page.dart';
import 'package:tracko/pages/split_page/SplitPage.dart';
import 'package:tracko/pages/transaction_list_page/transaction_list_page.dart';
import 'package:tracko/pages/account_page/accounts_overview_page.dart';
import 'package:tracko/pages/analytics_page/analytics_page.dart';
import 'package:flutter/material.dart';

const double tabIconSize = 30.0;

class HomeTab extends StatefulWidget {
  @override
  State<StatefulWidget> createState() {
    return _HomeTab();
  }
}

class _HomeTab extends State<HomeTab> with SingleTickerProviderStateMixin {
  late TabController tabController;

  int _selectedIndex = 2;

  /// Changes when the tabs have to load their data again.
  int _reloads = 0;
  // Keep Home (tab index 2) centered.

  @override
  initState() {
    super.initState();
    tabController = TabController(length: 5, vsync: this, initialIndex: 2);
    tabController.addListener(() {
      // Keep the tab index as the source of truth
      setState(() {
        _selectedIndex = tabController.index;
      });
    });
    afterLoggingIn();
  }

  afterLoggingIn() {
    WidgetUtil.setHomeTab(this);
  }

  @override
  dispose() {
    tabController.dispose();
    super.dispose();
  }

  /// The tabs, in the order of [_pages].
  static const _tabs = [
    (icon: Icons.account_circle, label: "Accounts"),
    (icon: Icons.monetization_on, label: "Budget"),
    (icon: Icons.home, label: "Home"),
    (icon: Icons.bar_chart, label: "Stats"),
    (icon: Icons.analytics, label: "Analytics"),
  ];

  void _select(int index) {
    setState(() => _selectedIndex = index);
    tabController.animateTo(index);
  }

  void _open(Widget page) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => page));

  Future<void> _addItem() async {
    final saved = await Navigator.pushNamed(context, "/add_item");
    if (saved == true && mounted) setState(() => _reloads++);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 900;
    return Scaffold(
      key: const Key('home_scaffold'),
      appBar: _titleBar(),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: _select,
              destinations: [
                for (final tab in _tabs)
                  NavigationDestination(icon: Icon(tab.icon), label: tab.label),
              ],
            ),
      body: isWide
          ? Row(
              children: [
                _rail(isExtended: width >= 1200),
                const VerticalDivider(width: 1),
                Expanded(child: _pages()),
              ],
            )
          : _pages(),
    );
  }

  AppBar _titleBar() {
    return AppBar(
      leading: IconButton(
        key: const Key('home_add_button'),
        iconSize: 35.0,
        icon: const Icon(Icons.add),
        onPressed: _addItem,
      ),
      title: const Text("Trako"),
      centerTitle: true,
      actions: [
        IconButton(
          tooltip: "Search",
          icon: const Icon(Icons.search),
          onPressed: () => Navigator.of(context).pushNamed('/search'),
        ),
        IconButton(
          tooltip: "Splits",
          icon: const Icon(Icons.call_split),
          onPressed: () => _open(SplitPage(showAppBar: true)),
        ),
        IconButton(
          tooltip: "Settings",
          icon: const Icon(Icons.settings),
          onPressed: () => _open(SettingsPage()),
        ),
      ],
    );
  }

  /// The tabs at the side, for a wide screen.
  Widget _rail({required bool isExtended}) {
    return NavigationRail(
      selectedIndex: _selectedIndex,
      onDestinationSelected: _select,
      // An extended rail has the labels next to the icons already.
      labelType: isExtended
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      extended: isExtended,
      destinations: [
        for (final tab in _tabs)
          NavigationRailDestination(
              icon: Icon(tab.icon), label: Text(tab.label)),
      ],
    );
  }

  Widget _pages() {
    return TabBarView(
      key: ValueKey(_reloads),
      physics: const NeverScrollableScrollPhysics(),
      controller: tabController,
      // Not const, or they would not notice when another month is selected.
      children: [
        AccountsOverviewPage(),
        BudgetPage(),
        TransactionListPage(embedded: true),
        StatsPage(),
        AnalyticsPage(showAppBar: false),
      ],
    );
  }
}
