import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:tracko/Utils/CommonUtil.dart';
import 'package:tracko/component/Indicator.dart';
import 'package:tracko/Utils/ChartUtil.dart';

class StatsPieChart extends StatefulWidget {
  final bool loading;
  final String? error;
  final List<ChartEntry> pieSeries;
  final double total;

  const StatsPieChart({
    Key? key,
    required this.loading,
    required this.error,
    required this.pieSeries,
    this.total = 0,
  }) : super(key: key);

  @override
  State<StatsPieChart> createState() => _StatsPieChartState();
}

class _StatsPieChartState extends State<StatsPieChart> {
  int touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return const SizedBox(
        height: 260,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (widget.error != null) {
      return const SizedBox.shrink();
    }
    if (widget.pieSeries.isEmpty) return _noData(context);

    final entries = List<ChartEntry>.from(widget.pieSeries);
    ChartUtil.prepareForChart(entries);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: _legend(entries),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [_ring(entries), _centre(entries)],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _noData(BuildContext context) {
    final color = Theme.of(context).hintColor;
    return SizedBox(
      height: 200,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.pie_chart_outline,
                size: 48, color: color.withOpacity(0.3)),
            const SizedBox(height: 8),
            Text('No data for this period',
                style: TextStyle(color: color.withOpacity(0.6), fontSize: 14)),
          ],
        ),
      ),
    );
  }

  /// Wraps, so that every category is in view.
  Widget _legend(List<ChartEntry> entries) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final (i, entry) in entries.indexed)
          Opacity(
            opacity: touchedIndex == -1 || touchedIndex == i ? 1.0 : 0.4,
            child: GestureDetector(
              onTap: () =>
                  setState(() => touchedIndex = touchedIndex == i ? -1 : i),
              child: Indicator(
                color: entry.color,
                text: entry.label,
                isSquare: true,
                size: 12,
                fontSize: 13,
                textColor: touchedIndex == i
                    ? Theme.of(context).textTheme.bodyLarge!.color!
                    : Colors.grey,
              ),
            ),
          ),
      ],
    );
  }

  Widget _ring(List<ChartEntry> entries) {
    return PieChart(
      PieChartData(
        pieTouchData: PieTouchData(
          touchCallback: (event, response) => setState(() {
            touchedIndex = event.isInterestedForInteractions
                ? response?.touchedSection?.touchedSectionIndex ?? -1
                : -1;
          }),
        ),
        startDegreeOffset: 270,
        borderData: FlBorderData(show: false),
        sectionsSpace: 2,
        centerSpaceRadius: 56,
        sections: _showingSections(entries),
      ),
    );
  }

  /// The amount of the category that was touched, or the total.
  Widget _centre(List<ChartEntry> entries) {
    final theme = Theme.of(context);
    final touched = touchedIndex != -1 && touchedIndex < entries.length
        ? entries[touchedIndex]
        : null;
    final amount = touched?.value.toDouble() ??
        entries.fold<double>(0.0, (sum, entry) => sum + entry.value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          touched?.label ?? 'Total',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: theme.hintColor,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 2),
        Text(
          CommonUtil.toCurrency(amount),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: touched?.color ?? theme.textTheme.bodyLarge?.color,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  List<PieChartSectionData> _showingSections(List<ChartEntry> data) {
    return List.generate(data.length, (i) {
      final isTouched = i == touchedIndex;
      final fontSize = isTouched ? 16.0 : 12.0;
      final radius = isTouched ? 55.0 : 45.0;
      final entry = data[i];

      return PieChartSectionData(
        color: entry.color,
        value: entry.percentage,
        title: '${entry.percentage.round()}%',
        radius: radius,
        titleStyle: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
          color: const Color(0xffffffff),
          shadows: const [Shadow(color: Colors.black26, blurRadius: 2)],
        ),
        badgeWidget: null,
      );
    });
  }
}
