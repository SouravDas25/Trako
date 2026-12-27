import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/components/line_chart/touched_point.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// Tells [onTouched] what was touched, and shows no tooltip of its own. A tap
/// next to the lines is null.
LineTouchData reportingTouch(
    List<NamedSeries> series, ValueChanged<TouchedPointData?> onTouched) {
  return LineTouchData(
    enabled: true,
    touchCallback: (event, response) {
      final hasEnded = event is FlTapUpEvent ||
          event is FlLongPressEnd ||
          event is FlPanEndEvent;
      // What was touched last stays in view.
      if (hasEnded) return;
      final spots = response?.lineBarSpots ?? const [];
      // The touched spots of all series are above each other.
      onTouched(spots.isEmpty
          ? null
          : TouchedPointData.of(series, spots.first.x.toInt()));
    },
    touchTooltipData: LineTouchTooltipData(
      getTooltipColor: (_) => Colors.transparent,
      tooltipPadding: EdgeInsets.zero,
      getTooltipItems: (spots) => [for (final _ in spots) null],
    ),
  );
}

/// Shows a tooltip next to the touched point of a single line.
LineTouchData singleTooltip(List<SeriesPoint> points, Color color) {
  return _tooltip((spot) {
    final index = spot.x.toInt();
    if (spot.x < 0 || index >= points.length) return null;
    return _tooltipItem(
      title: points[index].label,
      titleColor: Colors.black,
      text: CommonUtil.toCurrency(points[index].y),
      textColor: color,
    );
  });
}

/// Shows a tooltip with the touched point of each line.
LineTouchData multiTooltip(List<NamedSeries> series) {
  return _tooltip((spot) {
    if (spot.barIndex < 0 || spot.barIndex >= series.length) return null;
    final touched = series[spot.barIndex];
    final index = spot.x.toInt();
    final label = index >= 0 && index < touched.points.length
        ? touched.points[index].label
        : '';
    return _tooltipItem(
      title: touched.name,
      titleColor: touched.color,
      text: '$label  ${CommonUtil.toCurrency(spot.y)}',
      textColor: Colors.black,
    );
  });
}

LineTouchData _tooltip(LineTooltipItem? Function(LineBarSpot spot) item) =>
    LineTouchData(
      enabled: true,
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (_) => Colors.blueGrey,
        tooltipPadding: const EdgeInsets.all(8),
        getTooltipItems: (spots) => spots.map(item).toList(),
      ),
    );

LineTooltipItem _tooltipItem({
  required String title,
  required Color titleColor,
  required String text,
  required Color textColor,
}) {
  return LineTooltipItem(
    '$title\n',
    TextStyle(color: titleColor, fontWeight: FontWeight.bold),
    children: [
      TextSpan(
        text: text,
        style: TextStyle(color: textColor, fontWeight: FontWeight.w500),
      ),
    ],
  );
}
