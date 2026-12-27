import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

/// The amounts to the right of the chart, and the periods below it.
FlTitlesData chartAxes({
  required List<SeriesPoint> labels,

  /// Shows only one of this many labels, so that they do not overlap.
  required int labelStep,
  required double amountInterval,
  required double topSpace,
}) {
  return FlTitlesData(
    rightTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 64,
        interval: amountInterval,
        getTitlesWidget: (value, meta) =>
            _label(meta, CommonUtil.toCurrency(value), space: 6, fontSize: 9),
      ),
    ),
    topTitles: AxisTitles(
      axisNameWidget: const SizedBox.shrink(),
      axisNameSize: topSpace,
      sideTitles: const SideTitles(showTitles: false),
    ),
    leftTitles: const AxisTitles(
      sideTitles: SideTitles(showTitles: false, reservedSize: 0),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 32,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final index = value.round();
          final isBetweenPoints = (value - index).abs() > 0.001;
          if (isBetweenPoints ||
              index < 0 ||
              index >= labels.length ||
              index % labelStep != 0) {
            return const SizedBox.shrink();
          }
          return _label(meta, labels[index].label, space: 8, fontSize: 10);
        },
      ),
    ),
  );
}

Widget _label(TitleMeta meta, String text,
    {required double space, required double fontSize}) {
  return SideTitleWidget(
    axisSide: meta.axisSide,
    space: space,
    child: Text(
      text,
      style: TextStyle(fontSize: fontSize),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
