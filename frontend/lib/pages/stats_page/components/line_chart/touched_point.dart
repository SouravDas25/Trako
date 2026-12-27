import 'package:flutter/material.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// What every series says at the point of the chart that was touched.
class TouchedPointData {
  final int xIndex;
  final String label;

  /// The highest value first.
  final List<TouchedSeriesValue> values;

  const TouchedPointData({
    required this.xIndex,
    required this.label,
    required this.values,
  });

  factory TouchedPointData.of(List<NamedSeries> series, int xIndex) {
    var label = '';
    final values = <TouchedSeriesValue>[];
    for (final s in series) {
      final point = _pointAt(s.points, xIndex);
      if (point == null) continue;
      if (label.isEmpty) label = point.label;
      values.add(
          TouchedSeriesValue(name: s.name, value: point.y, color: s.color));
    }
    values.sort((a, b) => b.value.compareTo(a.value));
    return TouchedPointData(xIndex: xIndex, label: label, values: values);
  }

  static SeriesPoint? _pointAt(List<SeriesPoint> points, int xIndex) {
    if (xIndex < 0 || xIndex >= points.length) return null;
    // Nearly always the point at that index, unless one is missing.
    if (points[xIndex].x.toInt() == xIndex) return points[xIndex];
    for (final point in points) {
      if (point.x.toInt() == xIndex) return point;
    }
    return null;
  }
}

class TouchedSeriesValue {
  final String name;
  final double value;
  final Color color;

  const TouchedSeriesValue({
    required this.name,
    required this.value,
    required this.color,
  });
}
