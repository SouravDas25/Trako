import 'package:flutter/material.dart';
import 'package:tracko/Utils/SettingUtil.dart';
import 'package:tracko/pages/transaction_list_page/daily_transaction_view.dart';
import 'package:tracko/pages/transaction_list_page/monthly_summary_view.dart';
import 'package:tracko/pages/transaction_list_page/yearly_summary_view.dart';
import 'package:tracko/pages/stats_page/stats_page.dart';


/// The main container page for the transaction list.
/// It uses a [TabController] to switch between three levels of granularity:
/// 1. Daily: Detailed transactions for a specific month ([DailyTransactionView]).
/// 2. Monthly: Aggregated summaries for each month in a specific year ([MonthlySummaryView]).
/// 3. Yearly: Aggregated summaries for all years ([YearlySummaryView]).
/// It handles routing between these tabs when a user drills down from a year -> month -> day.
class TransactionListPage extends StatefulWidget {
  final List<int>? initialAccountIds;
  final bool embedded;

  const TransactionListPage({
    Key? key,
    this.initialAccountIds,
    this.embedded = false,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() {
    return _TransactionListPageState();
  }
}

class _TransactionListPageState extends State<TransactionListPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _selectedYear = DateTime.now().year;

  /// Changes when the views have to load their data again.
  int _reloads = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _selectedYear = SettingUtil.currentMonth.year;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TransactionListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync selected year with global current month if it changes externally or via Daily view
    if (SettingUtil.currentMonth.year != _selectedYear) {
      setState(() {
        _selectedYear = SettingUtil.currentMonth.year;
      });
    }
  }

  void _navigateToMonth(int year, int month) {
    setState(() {
      _selectedYear = year;
    });
    SettingUtil.setSelectedMonth(DateTime.utc(year, month));
    _tabController.animateTo(0); // Daily Tab
  }

  void _navigateToYear(int year) {
    setState(() {
      _selectedYear = year;
    });
    _tabController.animateTo(1); // Monthly Tab
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      children: [
        Container(
          color: Theme.of(context).appBarTheme.backgroundColor ??
              Theme.of(context).primaryColor,
          child: TabBar(
            controller: _tabController,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: "Daily"),
              Tab(text: "Monthly"),
              Tab(text: "Yearly"),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            key: ValueKey(_reloads),
            physics: const NeverScrollableScrollPhysics(),
            controller: _tabController,
            children: [
              DailyTransactionView(
                key: ValueKey(SettingUtil.currentMonth),
                initialAccountIds: widget.initialAccountIds,
                embedded: widget.embedded,
              ),
              MonthlySummaryView(
                year: _selectedYear,
                accountIds: widget.initialAccountIds,
                onMonthSelected: _navigateToMonth,
                onYearChanged: (year) {
                  setState(() {
                    _selectedYear = year;
                  });
                },
              ),
              YearlySummaryView(
                accountIds: widget.initialAccountIds,
                onYearSelected: _navigateToYear,
              ),
            ],
          ),
        ),
      ],
    );

    if (widget.embedded) {
      return content;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        centerTitle: true,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.restore_from_trash_outlined),
            tooltip: 'Recycle bin',
            onPressed: () async {
              final changed = await Navigator.of(context).pushNamed<bool>(
                '/history',
                arguments: {'initialFilter': 'DELETE'},
              );
              if (changed == true && mounted) setState(() => _reloads++);
            },
          ),
          if (widget.initialAccountIds != null &&
              widget.initialAccountIds!.length == 1)
            IconButton(
              icon: const Icon(Icons.bar_chart),
              tooltip: 'Stats',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StatsPage(
                      initialDate: SettingUtil.currentMonth,
                      initialAccountId: widget.initialAccountIds!.first,
                      showAppBar: true,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      body: content,
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final saved = await Navigator.pushNamed(context, '/add_item');
          if (saved == true && mounted) setState(() => _reloads++);
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
