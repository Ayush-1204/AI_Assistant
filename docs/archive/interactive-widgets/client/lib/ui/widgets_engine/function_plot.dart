import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:math_expressions/math_expressions.dart';

import '../theme/app_tokens.dart';
import 'widget_frame.dart';

/// Live formula plot: curves y = f(x, params) (or parametric x(t), y(t)) that redraw as the
/// user drags parameter sliders. Expressions are parsed with math_expressions (no eval).
///
/// JSON: {title, subtitle, expressions:[{label, expr} | {label, x, y}], params:[{name, label?, min, max, value, step?, unit?}],
///        x:{min,max} | t:{min,max}, mode?: "function"|"parametric", stats?:[{label, expr, unit?}]}
class FunctionPlotBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const FunctionPlotBlock({super.key, required this.data, this.embedded = false});

  @override
  State<FunctionPlotBlock> createState() => _FunctionPlotBlockState();
}

class _Param {
  final String name, label, unit;
  final double min, max, step;
  double value;
  _Param(this.name, this.label, this.min, this.max, this.step, this.value, this.unit);
}

class _Curve {
  final String label;
  final Expression? fx; // parametric x(t)
  final Expression fy;
  final Color color;
  _Curve(this.label, this.fx, this.fy, this.color);
}

class _FunctionPlotBlockState extends State<FunctionPlotBlock> {
  static const _samples = 400;
  final _parser = GrammarParser();
  late final List<_Param> _params;
  late final List<_Curve> _curves;
  late final List<(String, Expression, String)> _stats;
  late final bool _parametric;
  late final double _lo, _hi;
  final Set<int> _hidden = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    _parametric = asText(d['mode']) == 'parametric';
    final range = (d[_parametric ? 't' : 'x'] is Map) ? Map<String, dynamic>.from(d[_parametric ? 't' : 'x']) : const {};
    _lo = asDouble(range['min']) ?? (_parametric ? 0 : -10);
    _hi = asDouble(range['max']) ?? (_parametric ? 2 * math.pi : 10);

    _params = [
      for (final p in asMapList(d['params'], max: 8))
        () {
          final min = asDouble(p['min']) ?? 0, max = asDouble(p['max']) ?? 10;
          return _Param(asText(p['name']), asText(p['label'] ?? p['name']), min, max,
              asDouble(p['step']) ?? (max - min) / 100, (asDouble(p['value']) ?? min).clamp(min, max), asText(p['unit']));
        }(),
    ];

    final curves = <_Curve>[];
    final exprs = asMapList(d['expressions'], max: 12);
    try {
      for (var i = 0; i < exprs.length; i++) {
        final e = exprs[i];
        final fx = _parametric ? _parser.parse(_normalize(asText(e['x']))) : null;
        final fy = _parser.parse(_normalize(asText(_parametric ? e['y'] : (e['expr'] ?? e['y']))));
        curves.add(_Curve(asText(e['label'], 'Curve ${i + 1}'), fx, fy, seriesColor(i, e['color']?.toString())));
      }
    } catch (e) {
      _error = 'Couldn\'t read a formula: $e';
    }
    _curves = curves;

    _stats = [
      for (final s in asMapList(d['stats'], max: 4))
        if (s['expr'] != null)
          () {
            try {
              return (asText(s['label']), _parser.parse(_normalize(asText(s['expr']))), asText(s['unit']));
            } catch (_) {
              return null;
            }
          }(),
    ].whereType<(String, Expression, String)>().toList();
  }

  /// Accept common notation the model may use: ** for power, π, implicit "pi".
  String _normalize(String s) => s.replaceAll('**', '^').replaceAll('π', 'pi').replaceAll('·', '*');

  ContextModel _context(double v) {
    final cm = ContextModel()
      ..bindVariableName('pi', Number(math.pi))
      ..bindVariableName('e', Number(math.e))
      ..bindVariableName(_parametric ? 't' : 'x', Number(v));
    for (final p in _params) {
      cm.bindVariableName(p.name, Number(p.value));
    }
    return cm;
  }

  double? _eval(Expression e, double v) {
    try {
      final r = RealEvaluator(_context(v)).evaluate(e).toDouble();
      return r.isFinite ? r : null;
    } catch (_) {
      return null;
    }
  }

  List<FlSpot> _points(_Curve c) {
    final pts = <FlSpot>[];
    for (var i = 0; i <= _samples; i++) {
      final v = _lo + (_hi - _lo) * i / _samples;
      final y = _eval(c.fy, v);
      final x = c.fx == null ? v : _eval(c.fx!, v);
      if (x == null || y == null || y.abs() > 1e9) {
        // Break the line at undefined points (asymptotes, sqrt of negatives …)
        if (pts.isNotEmpty && pts.last != FlSpot.nullSpot) pts.add(FlSpot.nullSpot);
        continue;
      }
      pts.add(FlSpot(x, y));
    }
    return pts;
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null || _curves.isEmpty) {
      return Text(_error ?? 'No formulas to plot', style: AppText.caption.copyWith(color: AppColors.danger));
    }
    final axis = TextStyle(fontSize: 11, color: AppColors.textTertiary, fontFamily: 'monospace');
    final bars = [
      for (var i = 0; i < _curves.length; i++)
        if (!_hidden.contains(i))
          LineChartBarData(
            spots: _points(_curves[i]),
            color: _curves[i].color,
            barWidth: i == 0 ? 3 : 2,
            isCurved: false,
            dotData: const FlDotData(show: false),
          ),
    ];

    // Axis steps from the plotted data so labels stay readable (parametric x can span anything)
    final pts = bars.expand((b) => b.spots).where((p) => p != FlSpot.nullSpot).toList();
    double span(Iterable<double> v) => v.isEmpty ? 1 : v.reduce(math.max) - v.reduce(math.min);
    final xStep = niceInterval(span(pts.map((p) => p.x)), ticks: 8);
    final yStep = niceInterval(span(pts.map((p) => p.y)));

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_stats.isNotEmpty) ...[
          WidgetPanel(
            child: Wrap(
              spacing: AppSpace.xxl,
              runSpacing: AppSpace.md,
              children: [
                for (final (label, expr, unit) in _stats)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Text(
                        () {
                          final v = _eval(expr, 0);
                          return v == null ? '—' : formatNum(v, unit: unit);
                        }(),
                        style: const TextStyle(fontSize: 28, color: Colors.white, fontWeight: FontWeight.w300),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        // Legend (tap to hide a curve)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpace.lg,
          runSpacing: AppSpace.sm,
          children: [
            for (var i = 0; i < _curves.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: () => setState(() => _hidden.contains(i) ? _hidden.remove(i) : _hidden.add(i)),
                child: Opacity(
                  opacity: _hidden.contains(i) ? 0.35 : 1,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: _curves[i].color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(_curves[i].label, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                  ]),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.xl, AppSpace.xl, AppSpace.md),
          child: SizedBox(
            height: 300,
            child: LineChart(
              LineChartData(
                lineBarsData: bars,
                minX: _parametric ? null : _lo,
                maxX: _parametric ? null : _hi,
                gridData: FlGridData(
                  getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1, dashArray: [4, 4]),
                  getDrawingVerticalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.04), strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      interval: yStep,
                      getTitlesWidget: (v, meta) => onAxisGrid(v, meta.appliedInterval)
                          ? SideTitleWidget(meta: meta, child: Text(formatNum(v), style: axis))
                          : const SizedBox.shrink(),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: xStep,
                      getTitlesWidget: (v, meta) => onAxisGrid(v, meta.appliedInterval)
                          ? SideTitleWidget(meta: meta, child: Text(formatNum(v), style: axis))
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppColors.menu,
                    getTooltipItems: (spots) => spots
                        .map((s) => LineTooltipItem(
                              '${s.barIndex == 0 ? 'x = ${formatNum(s.x)}\n' : ''}y = ${formatNum(s.y)}',
                              TextStyle(color: bars[s.barIndex].color, fontSize: 12, fontWeight: FontWeight.w600),
                            ))
                        .toList(),
                  ),
                ),
              ),
              // Redraw immediately while dragging sliders
              duration: Duration.zero,
            ),
          ),
        ),
        if (_params.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          WidgetPanel(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.sm),
            child: Column(
              children: [
                for (final p in _params)
                  Row(
                    children: [
                      SizedBox(width: 150, child: Text(p.label, style: AppText.bodySmall)),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
                            thumbColor: Colors.white,
                            overlayColor: AppColors.accent.withValues(alpha: 0.2),
                            trackHeight: 3,
                          ),
                          child: Slider(
                            min: p.min,
                            max: p.max,
                            divisions: p.step > 0 ? ((p.max - p.min) / p.step).round().clamp(1, 1000) : null,
                            value: p.value,
                            onChanged: (v) => setState(() => p.value = v),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 84,
                        child: Text(formatNum(p.value, unit: p.unit.isEmpty ? null : p.unit),
                            textAlign: TextAlign.right, style: AppText.bodySmall.copyWith(fontFamily: 'monospace')),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }
}
