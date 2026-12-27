import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:tracko/component/horizontal_scroll_container.dart';
import 'package:tracko/pages/analytics_page/models/analytics_models.dart';
import 'package:tracko/pages/stats_page/components/line_chart/chart_axes.dart';
import 'package:tracko/pages/stats_page/components/line_chart/chart_lines.dart';
import 'package:tracko/pages/stats_page/components/line_chart/chart_touch.dart';
import 'package:tracko/pages/stats_page/components/line_chart/touched_point.dart';
import 'package:tracko/pages/stats_page/components/line_chart/zoom_buttons.dart';
import 'package:tracko/pages/stats_page/controllers/stats_controller.dart';

const double _kLeftReserved = 64.0;
const double _kPointSpacing = 50.0;
const double _kMinPointSpacing = 20.0;
const double _kMaxPointSpacing = 120.0;
const double _kMinLabelSpacing = 48.0;

/// The space above the plot, for the zoom buttons and the highest amount.
const double _kTopSpace = 32.0;

/// A line chart that can be zoomed by a pinch, the buttons or Ctrl and the wheel.
///
/// Shows [multiSeries] if it is given, and [series] otherwise.
class StatsLineChart extends StatefulWidget {
  final bool loading;
  final String? error;
  final List<SeriesPoint> series;
  final double seriesMaxY;
  final Color kindColor;
  final List<NamedSeries>? multiSeries;
  final ValueChanged<TouchedPointData?>? onPointTouched;

  const StatsLineChart({
    Key? key,
    required this.loading,
    required this.error,
    required this.series,
    required this.seriesMaxY,
    required this.kindColor,
    this.multiSeries,
    this.onPointTouched,
  }) : super(key: key);

  @override
  State<StatsLineChart> createState() => _StatsLineChartState();
}

class _StatsLineChartState extends State<StatsLineChart> {
  final ScrollController _scrollCtrl = ScrollController();
  double _pointSpacing = _kPointSpacing;

  // The usable chart width from the last LayoutBuilder pass.
  // Used to compute the minimum point spacing (= fit-all-in-screen).
  double _availableWidth = 0;

  // Multi-touch pinch tracking (Listener-based, no gesture arena).
  final Map<int, Offset> _pointers = {};
  double? _pinchStartDistance;
  double _spacingAtPinchStart = _kPointSpacing;

  bool get _isMultiSeries =>
      widget.multiSeries != null && widget.multiSeries!.isNotEmpty;

  /// The effective number of data points along the x-axis.
  /// In multi-series mode this is the length of the longest series.
  int get _effectiveSeriesLength {
    if (_isMultiSeries) {
      return widget.multiSeries!
          .fold<int>(0, (prev, s) => max(prev, s.points.length));
    }
    return widget.series.length;
  }

  @override
  void didUpdateWidget(covariant StatsLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = widget.series != oldWidget.series ||
        widget.multiSeries != oldWidget.multiSeries;
    if (changed && _effectiveSeriesLength > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
    }
  }

  void _scrollToEnd() {
    if (_scrollCtrl.hasClients && _scrollCtrl.position.maxScrollExtent > 0) {
      _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      final pts = _pointers.values.toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance;
      _spacingAtPinchStart = _pointSpacing;
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2 && _pinchStartDistance != null) {
      final pts = _pointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      final scale = dist / _pinchStartDistance!;
      final newSpacing = (_spacingAtPinchStart * scale)
          .clamp(_minPointSpacing, _kMaxPointSpacing);
      if ((newSpacing - _pointSpacing).abs() > 0.5) {
        setState(() => _pointSpacing = newSpacing);
      }
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) _pinchStartDistance = null;
  }

  void _onPointerCancel(PointerCancelEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) _pinchStartDistance = null;
  }

  double get _minPointSpacing {
    final seriesLen = _effectiveSeriesLength;
    if (seriesLen <= 0 || _availableWidth <= 0) return _kMinPointSpacing;
    // Zoom out floor: the spacing at which the whole chart fits in the view.
    return max(_availableWidth / seriesLen, 1.0);
  }

  void _applyZoomDelta(double delta) {
    // delta > 0 → zoom out; delta < 0 → zoom in
    const sensitivity = 0.005;
    final factor = 1.0 - delta * sensitivity;
    final newSpacing =
        (_pointSpacing * factor).clamp(_minPointSpacing, _kMaxPointSpacing);
    if ((newSpacing - _pointSpacing).abs() > 0.3) {
      setState(() => _pointSpacing = newSpacing);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (widget.error != null) return const SizedBox.shrink();
    if (_effectiveSeriesLength == 0) {
      return const SizedBox(
        height: 220,
        child: Center(child: Text('No chart data')),
      );
    }

    final lines = _isMultiSeries
        ? ChartLines.multi(widget.multiSeries!)
        : ChartLines.single(
            widget.series, widget.seriesMaxY, widget.kindColor);
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _updateAvailableWidth(constraints.maxWidth - _kLeftReserved);
          return _zoomableChart(lines, constraints.maxWidth - _kLeftReserved);
        },
      ),
    );
  }

  void _updateAvailableWidth(double width) {
    if (_availableWidth == width) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _availableWidth = width);
      _scrollToEnd();
    });
  }

  Widget _zoomableChart(ChartLines lines, double availableWidth) {
    final width =
        max(availableWidth, _effectiveSeriesLength * _pointSpacing);
    return Stack(
      children: [
        HorizontalScrollContainer(
          controller: _scrollCtrl,
          width: width,
          height: 220 + _kTopSpace,
          onCtrlScroll: _applyZoomDelta,
          child: LineChart(_chartData(lines, width)),
        ),
        // In the space above the plot.
        Positioned(
          top: 0,
          right: 0,
          child: ZoomButtons(
            onZoomOut: () => _applyZoomDelta(60),
            onZoomIn: () => _applyZoomDelta(-60),
          ),
        ),
      ],
    );
  }

  LineChartData _chartData(ChartLines lines, double width) {
    final amountInterval = lines.maxY / 4;
    return LineChartData(
      lineTouchData: _touchData(),
      minX: 0,
      maxX: lines.maxX,
      minY: 0,
      maxY: lines.maxY,
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        horizontalInterval: amountInterval,
      ),
      borderData: FlBorderData(show: false),
      titlesData: chartAxes(
        labels:
            _isMultiSeries ? widget.multiSeries!.first.points : widget.series,
        labelStep: _labelStep(width),
        amountInterval: amountInterval,
        topSpace: _kTopSpace,
      ),
      lineBarsData: lines.bars,
    );
  }

  LineTouchData _touchData() {
    if (!_isMultiSeries) return singleTooltip(widget.series, widget.kindColor);
    final onPointTouched = widget.onPointTouched;
    return onPointTouched == null
        ? multiTooltip(widget.multiSeries!)
        : reportingTouch(widget.multiSeries!, onPointTouched);
  }

  int _labelStep(double width) {
    final plotWidth = width - 2 * _kLeftReserved;
    final gaps = max(1, _effectiveSeriesLength - 1);
    return max(1, (_kMinLabelSpacing / (plotWidth / gaps)).ceil());
  }
}
