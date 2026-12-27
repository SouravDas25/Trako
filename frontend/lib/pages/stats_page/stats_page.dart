import 'package:flutter/material.dart';
import 'package:tracko/Utils/enums.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/component/date_range_picker.dart';
import 'package:tracko/models/category.dart';
import 'package:tracko/pages/stats_page/category_transactions_page.dart';
import 'package:tracko/pages/stats_page/components/stats_category_list.dart';
import 'package:tracko/pages/stats_page/components/stats_filter_section.dart';
import 'package:tracko/pages/stats_page/components/stats_period_header.dart';
import 'package:tracko/pages/stats_page/components/stats_pie_chart.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// The main Statistics dashboard page.
///
/// This page displays an overview of the user's financial statistics over a selected
/// date range (e.g., month, year, or custom range). It includes:
/// - A filter section to toggle between income/expense and select accounts.
/// - A pie chart showing the breakdown of expenses/income by category.
/// - A list of categories with their respective total amounts and progress bars.
///
/// The line chart has been relocated to the dedicated Analytics Page.
///
/// Tapping on a category in the list navigates to the [CategoryTransactionsPage]
/// for a detailed view of that category's transactions.
class StatsPage extends StatefulWidget {
  final DateTime? initialDate;
  final StatsKind? initialKind;
  final int? initialAccountId;
  final bool showAppBar;

  const StatsPage({
    super.key,
    this.initialDate,
    this.initialKind,
    this.initialAccountId,
    this.showAppBar = false,
  });

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late StatsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = StatsController(
      initialDate: widget.initialDate,
      initialKind: widget.initialKind,
      initialAccountId: widget.initialAccountId,
    );
    _controller.addListener(_onControllerUpdate);
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    super.dispose();
  }

  void _navigateToCategoryDetails(CategoryStat stat) {
    if (_controller.periodStart == null ||
        _controller.periodEndExclusive == null) {
      return;
    }

    final cat = Category();
    cat.id = stat.categoryId;
    cat.name = stat.categoryName;

    // Use transaction type based on current stats kind
    final txType = _controller.kind == StatsKind.expense
        ? TransactionType.DEBIT
        : TransactionType.CREDIT;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CategoryTransactionsPage(
          category: cat,
          startDate: _controller.periodStart!,
          endDate: _controller.periodEndExclusive!,
          range: _controller.range,
          transactionType: txType,
          accountId: _controller.selectedAccount?.id,
          accountName: _controller.selectedAccount?.name,
        ),
      ),
    );
  }

  Future<void> _changeRange(StatsRange range) async {
    if (range != StatsRange.custom) return _controller.setRange(range);
    final now = DateTime.now();
    final picked = await showCustomDateRangePicker(
      context: context,
      initialStart:
          _controller.customStartDate ?? DateTime(now.year, now.month, 1),
      initialEnd: _controller.customEndDate ?? now,
    );
    if (picked != null) _controller.setCustomRange(picked.start, picked.end);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          if (widget.showAppBar)
            const SliverAppBar(
              title: Text("Statistics"),
              pinned: true,
            ),
          SliverToBoxAdapter(
            child: StatsFilterSection(
              range: _controller.range,
              kind: _controller.kind,
              selectedAccount: _controller.selectedAccount,
              accounts: _controller.accounts,
              onRangeChanged: _changeRange,
              onKindChanged: _controller.setKind,
              onAccountChanged: _controller.setAccount,
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: StatsPeriodHeader(_controller),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: AppCard(
                padding: const EdgeInsets.all(8),
                child: StatsPieChart(
                  loading: _controller.loading,
                  error: _controller.error,
                  pieSeries: _controller.pieSeries,
                  total: _controller.total,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: StatsCategoryList(
              loading: _controller.loading,
              error: _controller.error,
              stats: _controller.stats,
              total: _controller.total,
              kindColor: _controller.kindColor,
              onCategoryTap: _navigateToCategoryDetails,
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 80)),
        ],
      ),
    );
  }
}
