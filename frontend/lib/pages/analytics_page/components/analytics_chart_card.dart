import 'package:flutter/material.dart';
import 'package:tracko/component/app_card.dart';
import 'package:tracko/pages/analytics_page/controllers/analytics_controller.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/components/line_chart/touched_point.dart';
import 'package:tracko/pages/stats_page/components/stats_line_chart.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// The chart, with arrows above it to go to another period.
class AnalyticsChartCard extends StatelessWidget {
  final AnalyticsController controller;
  final Color kindColor;

  /// Shows a line for each group, and tells what was touched.
  final bool isGrouped;
  final ValueChanged<TouchedPointData?> onPointTouched;

  const AnalyticsChartCard({
    super.key,
    required this.controller,
    required this.kindColor,
    required this.isGrouped,
    required this.onPointTouched,
  });

  @override
  Widget build(BuildContext context) {
    final groups = controller.groupedSeries;
    return AppCard(
      style: AppCardStyle.raised,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: _period(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: StatsLineChart(
              loading: false,
              error: null,
              series: groups.isEmpty ? <SeriesPoint>[] : groups.first.points,
              seriesMaxY: controller.seriesMaxY,
              kindColor: kindColor,
              multiSeries: isGrouped ? groups : null,
              onPointTouched: isGrouped ? onPointTouched : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _period(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _arrow(context, Icons.chevron_left_rounded, -1),
        Flexible(
          child: Text(
            controller.formattedDateRange,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).textTheme.bodyLarge?.color,
            ),
          ),
        ),
        _arrow(context, Icons.chevron_right_rounded, 1),
      ],
    );
  }

  Widget _arrow(BuildContext context, IconData icon, int direction) {
    final isCustom = controller.datePreset == DateRangePreset.custom;
    final color = Theme.of(context).hintColor;
    return IconButton(
      icon: Icon(icon,
          color: isCustom ? color.withOpacity(0.3) : color, size: 22),
      onPressed: isCustom ? null : () => controller.shiftDateRange(direction),
      splashRadius: 20,
    );
  }
}
