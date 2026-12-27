import 'package:flutter/material.dart';
import 'package:tracko/component/amount_text.dart';
import 'package:tracko/pages/analytics_page/components/analytics_chart_card.dart';
import 'package:tracko/pages/analytics_page/components/analytics_touch_details.dart';
import 'package:tracko/component/date_range_picker.dart';
import 'package:tracko/pages/analytics_page/components/analytics_empty_state.dart';
import 'package:tracko/pages/analytics_page/components/analytics_filter_section.dart';
import 'package:tracko/pages/analytics_page/components/series_legend.dart';
import 'package:tracko/pages/analytics_page/controllers/analytics_controller.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/components/line_chart/touched_point.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

class AnalyticsPage extends StatefulWidget {
  final bool showAppBar;

  const AnalyticsPage({
    super.key,
    this.showAppBar = true,
  });

  @override
  State<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<AnalyticsPage> {
  late AnalyticsController _controller;
  TouchedPointData? _touchedPoint;

  @override
  void initState() {
    super.initState();
    _controller = AnalyticsController();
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

  Color get _kindColor =>
      _controller.kind == StatsKind.expense ? Colors.red : Colors.green;

  Future<void> _changeDatePreset(DateRangePreset preset) async {
    if (preset != DateRangePreset.custom) {
      return _controller.setDatePreset(preset);
    }
    final picked = await showCustomDateRangePicker(
      context: context,
      initialStart: _controller.startDate,
      initialEnd: _controller.endDate,
    );
    if (picked != null) {
      _controller.setCustomDateRange(picked.start, picked.end);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isGrouped = _controller.groupBy != GroupByMode.none &&
        _controller.groupedSeries.length > 1;
    return Scaffold(
      appBar: widget.showAppBar ? AppBar(title: const Text("Analytics")) : null,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _filters()),
          SliverToBoxAdapter(child: _chart(isGrouped)),
          if (_touchedPoint != null && isGrouped)
            SliverToBoxAdapter(
              child: AnalyticsTouchDetails(
                data: _touchedPoint!,
                kindColor: _kindColor,
                onClose: () => setState(() => _touchedPoint = null),
              ),
            ),
          SliverToBoxAdapter(
            child: SeriesLegend(
              series: _controller.groupedSeries,
              groupBy: _controller.groupBy,
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 80)),
        ],
      ),
    );
  }

  Widget _filters() {
    return AnalyticsFilterSection(
      granularity: _controller.granularity,
      datePreset: _controller.datePreset,
      kind: _controller.kind,
      selectedAccount: _controller.selectedAccount,
      accounts: _controller.accounts,
      selectedCategory: _controller.selectedCategory,
      categories: _controller.categories,
      groupBy: _controller.groupBy,
      onGranularityChanged: _controller.setGranularity,
      onDatePresetChanged: _changeDatePreset,
      onKindChanged: _controller.setKind,
      onAccountChanged: _controller.setAccount,
      onCategoryChanged: _controller.setCategory,
      onGroupByChanged: _controller.setGroupBy,
    );
  }

  /// The chart with the total above it, or why there is none.
  Widget _chart(bool isGrouped) {
    if (_controller.loading) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_controller.error != null) return _error(_controller.error!);
    if (_controller.groupedSeries.every((s) => s.points.isEmpty)) {
      return const AnalyticsEmptyState();
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: _total(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: AnalyticsChartCard(
            controller: _controller,
            kindColor: _kindColor,
            isGrouped: isGrouped,
            onPointTouched: (data) => setState(() => _touchedPoint = data),
          ),
        ),
      ],
    );
  }

  Widget _total() {
    return Row(
      children: [
        Text(
          'Total',
          style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
        ),
        const SizedBox(width: 8),
        AmountText(amount: _controller.total, color: _kindColor, fontSize: 15),
      ],
    );
  }

  Widget _error(String message) {
    return SizedBox(
      height: 220,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _controller.retry,
              child: const Text("Retry"),
            ),
          ],
        ),
      ),
    );
  }
}
