import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:math_expressions/math_expressions.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Live formula plot: curves y = f(x, params) (or parametric x(t), y(t)) that redraw as the
/// user drags parameter sliders. Expressions are parsed with math_expressions (no eval).
///
/// Real-time animation: in function mode any formula that uses `t` (or `time`) is animated with
/// t = elapsed seconds × speed (e.g. a travelling wave "A*sin(k*x - w*t)"); in parametric mode,
/// where t is the curve parameter, use `time` instead. Play/pause and speed controls appear.
///
/// JSON: {title, subtitle, expressions:[{label, expr} | {label, x, y}], params:[{name, label?, min, max, value, step?, unit?}],
///        x:{min,max} | t:{min,max}, y?:{min,max}, mode?: "function"|"parametric", animate?: bool, speed?: num,
///        stats?:[{label, expr, unit?}]}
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

class _FunctionPlotBlockState extends State<FunctionPlotBlock> with SingleTickerProviderStateMixin {
  final _parser = GrammarParser();
  late final List<_Param> _params;
  late final List<_Curve> _curves;
  late final List<(String, Expression, String)> _stats;
  late final bool _parametric;
  late final double _lo, _hi;
  final Set<int> _hidden = {};
  String? _error;

  // ── Real-time animation ──
  bool _animated = false;
  bool _playing = true;
  double _speed = 1;
  double _time = 0; // seconds of animation time shown
  Duration _lastTick = Duration.zero;
  Ticker? _ticker;

  // Fixed y-range from JSON, or an envelope that only grows while animating (no axis jitter).
  double? _yMinFixed, _yMaxFixed;
  double? _yEnvLo, _yEnvHi;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    _parametric = asText(d['mode']) == 'parametric';
    final range = (d[_parametric ? 't' : 'x'] is Map) ? Map<String, dynamic>.from(d[_parametric ? 't' : 'x']) : const {};
    _lo = asDouble(range['min']) ?? (_parametric ? 0 : -10);
    _hi = asDouble(range['max']) ?? (_parametric ? 2 * math.pi : 10);
    if (d['y'] is Map) {
      final y = Map<String, dynamic>.from(d['y']);
      _yMinFixed = asDouble(y['min']);
      _yMaxFixed = asDouble(y['max']);
    }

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
    final sources = <String>[];
    try {
      for (var i = 0; i < exprs.length; i++) {
        final e = exprs[i];
        final xs = _parametric ? _normalize(asText(e['x'])) : null;
        final ys = _normalize(asText(_parametric ? e['y'] : (e['expr'] ?? e['y'])));
        sources.addAll([if (xs != null) xs, ys]);
        final fx = xs == null ? null : _parser.parse(xs);
        final fy = _parser.parse(ys);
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
              sources.add(_normalize(asText(s['expr'])));
              return (asText(s['label']), _parser.parse(_normalize(asText(s['expr']))), asText(s['unit']));
            } catch (_) {
              return null;
            }
          }(),
    ].whereType<(String, Expression, String)>().toList();

    // Animate when a formula uses the time variable (or the JSON asks for it explicitly).
    final timeVar = _parametric ? RegExp(r'\btime\b') : RegExp(r'\b(t|time)\b');
    _animated = d['animate'] is bool ? d['animate'] as bool : sources.any(timeVar.hasMatch);
    _speed = (asDouble(d['speed']) ?? 1).clamp(0.1, 4);
    if (_animated && _error == null) {
      _ticker = createTicker(_onTick)..start();
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (!_playing || !mounted) return;
    setState(() => _time += dt * _speed);
  }

  void _togglePlay() => setState(() => _playing = !_playing);

  void _restart() => setState(() {
        _time = 0;
        _resetEnvelope();
      });

  void _resetEnvelope() {
    _yEnvLo = null;
    _yEnvHi = null;
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  /// Accept common notation the model may use: ** for power, π, implicit "pi".
  String _normalize(String s) => s.replaceAll('**', '^').replaceAll('π', 'pi').replaceAll('·', '*');

  ContextModel _baseContext() {
    final cm = ContextModel()
      ..bindVariableName('pi', Number(math.pi))
      ..bindVariableName('e', Number(math.e))
      ..bindVariableName('time', Number(_time));
    if (!_parametric) cm.bindVariableName('t', Number(_time));
    for (final p in _params) {
      cm.bindVariableName(p.name, Number(p.value));
    }
    return cm;
  }

  double? _evalWith(RealEvaluator ev, Expression e) {
    try {
      final r = ev.evaluate(e).toDouble();
      return r.isFinite ? r : null;
    } catch (_) {
      return null;
    }
  }

  List<FlSpot> _points(_Curve c) {
    // One context per curve per frame; only the sampled variable is rebound per point.
    final samples = _animated ? 240 : 400;
    final cm = _baseContext();
    final ev = RealEvaluator(cm);
    final variable = _parametric ? 't' : 'x';
    final pts = <FlSpot>[];
    for (var i = 0; i <= samples; i++) {
      final v = _lo + (_hi - _lo) * i / samples;
      cm.bindVariableName(variable, Number(v));
      final y = _evalWith(ev, c.fy);
      final x = c.fx == null ? v : _evalWith(ev, c.fx!);
      if (x == null || y == null || y.abs() > 1e9) {
        // Break the line at undefined points (asymptotes, sqrt of negatives …)
        if (pts.isNotEmpty && pts.last != FlSpot.nullSpot) pts.add(FlSpot.nullSpot);
        continue;
      }
      pts.add(FlSpot(x, y));
    }
    return pts;
  }

  double? _statValue(Expression e) {
    final cm = _baseContext()..bindVariableName(_parametric ? 't' : 'x', Number(0));
    return _evalWith(RealEvaluator(cm), e);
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

    double? minY = _yMinFixed, maxY = _yMaxFixed;
    if (_animated && pts.isNotEmpty) {
      final lo = pts.map((p) => p.y).reduce(math.min), hi = pts.map((p) => p.y).reduce(math.max);
      _yEnvLo = math.min(_yEnvLo ?? lo, lo);
      _yEnvHi = math.max(_yEnvHi ?? hi, hi);
      final pad = ((_yEnvHi! - _yEnvLo!) * 0.08).clamp(0.1, double.infinity);
      minY ??= _yEnvLo! - pad;
      maxY ??= _yEnvHi! + pad;
    }
    final yStep = (minY != null && maxY != null) ? niceInterval(maxY - minY) : niceInterval(span(pts.map((p) => p.y)));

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
                          final v = _statValue(expr);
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
                onTap: () => setState(() {
                  _hidden.contains(i) ? _hidden.remove(i) : _hidden.add(i);
                  _resetEnvelope();
                }),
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
                minY: minY,
                maxY: maxY,
                clipData: const FlClipData.all(),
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
                  // Hover tooltips flicker on a moving curve, so only show them while paused.
                  enabled: !_animated || !_playing,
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
              // Redraw immediately while dragging sliders / animating
              duration: Duration.zero,
            ),
          ),
        ),
        if (_animated) ...[
          const SizedBox(height: AppSpace.sm),
          _PlaybackBar(
            playing: _playing,
            time: _time,
            speed: _speed,
            onToggle: _togglePlay,
            onRestart: _restart,
            onSpeed: (s) => setState(() => _speed = s),
          ),
        ],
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
                            onChanged: (v) => setState(() {
                              p.value = v;
                              _resetEnvelope();
                            }),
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

/// Play/pause, restart, live clock and speed chips for animated plots.
class _PlaybackBar extends StatelessWidget {
  final bool playing;
  final double time, speed;
  final VoidCallback onToggle, onRestart;
  final ValueChanged<double> onSpeed;
  const _PlaybackBar({
    required this.playing,
    required this.time,
    required this.speed,
    required this.onToggle,
    required this.onRestart,
    required this.onSpeed,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: playing ? 'Pause' : 'Play',
          onPressed: onToggle,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
        ),
        IconButton(
          tooltip: 'Restart',
          onPressed: onRestart,
          icon: Icon(Icons.replay_rounded, color: AppColors.textSecondary, size: 20),
        ),
        const SizedBox(width: AppSpace.sm),
        Text('t = ${time.toStringAsFixed(1)} s', style: AppText.caption.copyWith(fontFamily: 'monospace', color: AppColors.textSecondary)),
        const Spacer(),
        for (final s in const [0.5, 1.0, 2.0])
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              onTap: () => onSpeed(s),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: speed == s ? AppColors.accentSoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(color: speed == s ? AppColors.accent : AppColors.border),
                ),
                child: Text('${s == s.roundToDouble() ? s.toInt() : s}×',
                    style: AppText.caption.copyWith(color: speed == s ? Colors.white : AppColors.textSecondary)),
              ),
            ),
          ),
      ],
    );
  }
}
