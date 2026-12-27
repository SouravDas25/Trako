import 'package:flutter/material.dart';
import 'package:tracko/component/load_error_view.dart';
import 'package:tracko/component/interfaces.dart';
import 'package:tracko/controllers/TransactionController.dart';
import 'package:tracko/models/transaction_period_summary.dart';
import 'package:tracko/pages/transaction_list_page/period_summary_table.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';

/// A view that displays a list of aggregated transaction summaries for all active years.
///
/// It includes:
/// - A scrollable, pull-to-refresh list of yearly summaries.
/// - Tapping on a year navigates the user to the `MonthlySummaryView` for that specific year.
class YearlySummaryView extends StatefulWidget {
  final List<int>? accountIds;
  final int? categoryId;
  final Function(int year) onYearSelected;

  const YearlySummaryView({
    Key? key,
    this.accountIds,
    this.categoryId,
    required this.onYearSelected,
  }) : super(key: key);

  @override
  _YearlySummaryViewState createState() => _YearlySummaryViewState();
}

class _YearlySummaryViewState extends RefreshableState<YearlySummaryView> {
  final RefreshController _refreshController = RefreshController();
  List<TransactionPeriodSummary> _summaries = [];
  bool _isLoading = false;

  @override
  Future<void> refresh() async {
    if (_isLoading) return;
    try {
      if (mounted) setState(() => _isLoading = true);

      final summaries = await TransactionController.getYearlySummaries(
        accountIds: widget.accountIds,
        categoryId: widget.categoryId,
      );

      if (mounted) {
        setState(() {
          _summaries = summaries;
          _isLoading = false;
        });
        _refreshController.refreshCompleted();
        loadCompleteView();
      }
    } catch (e) {
      _isLoading = false;
      if (!mounted) return;
      _refreshController.refreshFailed();
      loadFallbackView();
    }
  }

  @override
  asyncLoad() async {
    await refresh();
  }

  @override
  Widget completeWidget(BuildContext context) {
    return SmartRefresher(
      controller: _refreshController,
      enablePullDown: true,
      onRefresh: refresh,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PeriodSummaryHeader(period: "Year"),
          for (final (i, summary) in _summaries.indexed)
            PeriodSummaryRow(
              title: "${summary.year}",
              summary: summary,
              index: i,
              onTap: () => widget.onYearSelected(summary.year),
            ),
        ],
      ),
    );
  }

  @override
  Widget fallbackWidget(BuildContext context) {
    return LoadErrorView(
        message: 'Could not load the summary.', onRetry: retryLoad);
  }
}
