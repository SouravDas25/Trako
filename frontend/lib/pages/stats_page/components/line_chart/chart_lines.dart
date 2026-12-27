import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// The lines of the chart, and how far they reach.
class ChartLines {
  final List<LineChartBarData> bars;
  final double maxX;
  final double maxY;

  const ChartLines._(
      {required this.bars, required this.maxX, required this.maxY});

  /// One line with a coloured area below it.
  factory ChartLines.single(
      List<SeriesPoint> points, double seriesMaxY, Color color) {
    final spots = _spots(points);
    return ChartLines._(
      maxX: spots.isEmpty ? 1.0 : spots.last.x,
      maxY: seriesMaxY <= 0 ? 1.0 : seriesMaxY,
      bars: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          gradient: LinearGradient(colors: [color.withOpacity(0.5), color]),
          barWidth: 4,
          isStrokeCapRound: true,
          dotData: _dots(points, color),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              colors: [color.withOpacity(0.25), color.withOpacity(0.0)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
      ],
    );
  }

  /// One line for each of [series], in its own colour.
  factory ChartLines.multi(List<NamedSeries> series) {
    var maxX = 0.0;
    var maxY = 0.0;
    final bars = <LineChartBarData>[];
    for (final s in series) {
      final spots = _spots(s.points);
      if (spots.isNotEmpty) maxX = max(maxX, spots.last.x);
      for (final spot in spots) {
        maxY = max(maxY, spot.y);
      }
      bars.add(
        LineChartBarData(
          spots: spots,
          isCurved: true,
          color: s.color,
          barWidth: 3,
          isStrokeCapRound: true,
          dotData: _dots(s.points, s.color),
          belowBarData: BarAreaData(show: false),
        ),
      );
    }
    return ChartLines._(
      bars: bars,
      maxX: maxX <= 0 ? 1.0 : maxX,
      maxY: maxY <= 0 ? 1.0 : maxY,
    );
  }

  /// At least two spots, if there are any, because fl_chart needs that many to
  /// draw a line.
  static List<FlSpot> _spots(List<SeriesPoint> points) {
    final spots = [for (final p in points) FlSpot(p.x, p.y)];
    if (spots.length == 1) spots.add(FlSpot(spots[0].x + 1, spots[0].y));
    return spots;
  }

  /// A single point is hard to see on a line, so it gets a dot.
  static FlDotData _dots(List<SeriesPoint> points, Color color) => FlDotData(
        show: points.length == 1,
        getDotPainter: (spot, percent, barData, index) => FlDotCirclePainter(
          radius: 4,
          color: color,
          strokeWidth: 2,
          strokeColor: Colors.white,
        ),
      );
}
