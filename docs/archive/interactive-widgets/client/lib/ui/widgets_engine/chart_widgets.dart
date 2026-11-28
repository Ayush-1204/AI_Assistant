import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'basic_widgets.dart';
import 'widget_frame.dart';

const _kMaxSeries = 12;
const _kMaxPoints = 500;

class _Series {
  final String name;
  final List<double?> values;
  final List<List<double>> points; // scatter/bubble [x,y,(size)], candlestick [o,h,l,c]
  final Color color;
  _Series(this.name, this.values, this.points, this.color);
}

/// One widget for every common chart kind; data comes from a `widget:chart` block.
///
/// JSON: {kind, title, subtitle, x:[labels], series:[{name, values:[…], color?}], unit?,
///        stats?:[{label,value}], bins? (histogram), y_label?}
class ChartBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const ChartBlock({super.key, required this.data, this.embedded = false});

  @override
  State<ChartBlock> createState() => _ChartBlockState();
}

class _ChartBlockState extends State<ChartBlock> {
  final Set<int> _hidden = {};
  int? _touchedSlice;

  String get _kind => asText(widget.data['kind'], 'bar').toLowerCase().replaceAll('-', '_');
  String? get _unit => widget.data['unit']?.toString();

  late final List<String> _labels =
      ((widget.data['x'] ?? widget.data['labels']) as List?)?.map((e) => e.toString()).take(_kMaxPoints).toList() ?? [];

  late final List<_Series> _series = _parseSeries();

  List<_Series> _parseSeries() {
    final raw = asMapList(widget.data['series'], max: _kMaxSeries);
    // Allow pie-style shorthand: items:[{label,value}]
    if (raw.isEmpty && widget.data['items'] is List) {
      final items = asMapList(widget.data['items'], max: _kMaxPoints);
      _labels.addAll(items.map((i) => asText(i['label'])));
      return [_Series('Value', items.map((i) => asDouble(i['value'])).toList(), const [], seriesColor(0))];
    }
    return [
      for (var i = 0; i < raw.length; i++)
        _Series(
          asText(raw[i]['name'], 'Series ${i + 1}'),
          ((raw[i]['values'] as List?) ?? const [])
              .take(_kMaxPoints)
              .map((v) => v is List ? null : asDouble(v))
              .toList(),
          ((raw[i]['values'] as List?) ?? const [])
              .take(_kMaxPoints)
              .whereType<List>()
              .map((p) => p.map((e) => asDouble(e) ?? 0).toList())
              .toList(),
          seriesColor(i, raw[i]['color']?.toString()),
        ),
    ];
  }

  List<int> get _visible => [for (var i = 0; i < _series.length; i++) if (!_hidden.contains(i)) i];

  // ── shared axis styling ──
  TextStyle get _axisStyle => TextStyle(fontSize: 11, color: AppColors.textTertiary, fontFamily: 'monospace');

  FlGridData get _grid => _gridEvery(null);

  /// Grid lines on the same step as the value-axis labels (otherwise rotated bars get a line per unit).
  FlGridData _gridEvery(double? interval) => FlGridData(
        drawVerticalLine: false,
        horizontalInterval: interval,
        getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.08), strokeWidth: 1, dashArray: [4, 4]),
      );

  FlTitlesData _titles({bool categorical = true, bool hideBottom = false, double? yInterval, double? xInterval}) {
    final step = (_labels.length / 8).ceil().clamp(1, 1000);
    return FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 52,
          interval: yInterval,
          getTitlesWidget: (value, meta) => onAxisGrid(value, meta.appliedInterval)
              ? SideTitleWidget(meta: meta, child: Text(formatNum(value, unit: _unit), style: _axisStyle))
              : const SizedBox.shrink(),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: !hideBottom,
          reservedSize: 32,
          interval: categorical ? 1 : xInterval,
          getTitlesWidget: (value, meta) {
            if (!categorical) {
              if (!onAxisGrid(value, meta.appliedInterval)) return const SizedBox.shrink();
              return SideTitleWidget(meta: meta, child: Text(formatNum(value), style: _axisStyle));
            }
            final i = value.round();
            if (i < 0 || i >= _labels.length || i % step != 0 || value != i.toDouble()) return const SizedBox.shrink();
            return SideTitleWidget(
              meta: meta,
              child: Text(_labels[i], style: _axisStyle, overflow: TextOverflow.ellipsis),
            );
          },
        ),
      ),
    );
  }

  String _labelAt(int i) => i >= 0 && i < _labels.length ? _labels[i] : '${i + 1}';

  // ── chart builders ──
  Widget _lineChart() {
    final kind = _kind;
    final stacked = kind == 'stacked_area';
    final area = kind == 'area' || stacked;
    final running = List<double>.filled(_labels.isEmpty ? _kMaxPoints : _labels.length, 0);
    final bars = <LineChartBarData>[];
    for (final si in _visible) {
      final s = _series[si];
      final spots = <FlSpot>[];
      for (var i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) {
          spots.add(FlSpot.nullSpot);
          continue;
        }
        final y = stacked && i < running.length ? (running[i] += v) : v;
        spots.add(FlSpot(i.toDouble(), y));
      }
      bars.add(LineChartBarData(
        spots: spots,
        color: s.color,
        barWidth: 2.5,
        isCurved: kind != 'step_line',
        curveSmoothness: 0.3,
        preventCurveOverShooting: true,
        isStepLineChart: kind == 'step_line',
        dotData: FlDotData(show: s.values.length <= 24),
        belowBarData: BarAreaData(
          show: area,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [s.color.withValues(alpha: 0.35), s.color.withValues(alpha: 0.02)],
          ),
        ),
      ));
    }
    final ys = bars.expand((b) => b.spots).where((p) => p != FlSpot.nullSpot).map((p) => p.y).toList();
    final yLo = ys.isEmpty ? 0.0 : ys.reduce(math.min), yHi = ys.isEmpty ? 1.0 : ys.reduce(math.max);
    final yRange = yHi > yLo ? yHi - yLo : math.max(yHi.abs(), 1.0);
    return LineChart(LineChartData(
      lineBarsData: bars,
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(yInterval: niceInterval(yRange)),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          getTooltipColor: (_) => AppColors.menu,
          getTooltipItems: (spots) => spots.map((t) {
            final s = _series[_visible[t.barIndex]];
            final raw = s.values[t.spotIndex] ?? t.y;
            return LineTooltipItem(
              '${t.barIndex == 0 ? '${_labelAt(t.spotIndex)}\n' : ''}${s.name}: ${formatNum(raw, unit: _unit)}',
              TextStyle(color: s.color, fontSize: 12, fontWeight: FontWeight.w600),
            );
          }).toList(),
        ),
      ),
    ));
  }

  Widget _barChart() {
    final kind = _kind;
    final stacked = kind == 'stacked_bar';
    final horizontal = kind == 'hbar';
    final visible = _visible;
    final count = _series.isEmpty ? 0 : _series.map((s) => s.values.length).reduce(math.max);
    final groupWidth = 260 / math.max(count, 1);
    final rodWidth = (stacked || visible.length == 1 ? groupWidth * 0.8 : groupWidth * 0.8 / visible.length).clamp(4.0, 36.0);

    final groups = <BarChartGroupData>[];
    for (var i = 0; i < count; i++) {
      if (stacked) {
        double acc = 0;
        final items = <BarChartRodStackItem>[];
        for (final si in visible) {
          final v = (i < _series[si].values.length ? _series[si].values[i] : null) ?? 0;
          items.add(BarChartRodStackItem(acc, acc + v, _series[si].color));
          acc += v;
        }
        groups.add(BarChartGroupData(x: i, barRods: [
          BarChartRodData(toY: acc, width: rodWidth, rodStackItems: items, color: Colors.transparent,
              borderRadius: BorderRadius.circular(6)),
        ]));
      } else {
        groups.add(BarChartGroupData(
          x: i,
          barsSpace: 3,
          barRods: [
            for (final si in visible)
              BarChartRodData(
                toY: (i < _series[si].values.length ? _series[si].values[i] : null) ?? 0,
                color: _series[si].color,
                width: rodWidth,
                borderRadius: BorderRadius.circular(6),
              ),
          ],
        ));
      }
    }
    final maxY = groups.expand((g) => g.barRods).fold<double>(0, (m, r) => math.max(m, r.toY));
    return BarChart(BarChartData(
      barGroups: groups,
      rotationQuarterTurns: horizontal ? 1 : 0,
      gridData: _gridEvery(niceInterval(maxY)),
      borderData: FlBorderData(show: false),
      titlesData: _titles(yInterval: niceInterval(maxY)),
      alignment: BarChartAlignment.spaceAround,
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => AppColors.menu,
          getTooltipItem: (group, gi, rod, ri) {
            final lines = <String>[_labelAt(group.x)];
            if (stacked) {
              for (final si in visible) {
                final v = group.x < _series[si].values.length ? _series[si].values[group.x] : null;
                lines.add('${_series[si].name}: ${formatNum(v ?? 0, unit: _unit)}');
              }
              lines.add('Total: ${formatNum(rod.toY, unit: _unit)}');
            } else {
              lines.add('${_series[visible[ri]].name}: ${formatNum(rod.toY, unit: _unit)}');
            }
            return BarTooltipItem(lines.join('\n'), const TextStyle(color: Colors.white, fontSize: 12));
          },
        ),
      ),
    ));
  }

  Widget _histogram() {
    final samples = _series.isEmpty ? <double>[] : _series.first.values.whereType<double>().toList();
    if (samples.isEmpty) return const SizedBox.shrink();
    final bins = (asDouble(widget.data['bins']) ?? 10).toInt().clamp(2, 50);
    final lo = samples.reduce(math.min), hi = samples.reduce(math.max);
    final width = hi == lo ? 1.0 : (hi - lo) / bins;
    final counts = List<int>.filled(bins, 0);
    for (final s in samples) {
      counts[((s - lo) / width).floor().clamp(0, bins - 1)]++;
    }
    _labels
      ..clear()
      ..addAll([for (var b = 0; b < bins; b++) formatNum(lo + b * width)]);
    final color = _series.first.color;
    return BarChart(BarChartData(
      barGroups: [
        for (var b = 0; b < bins; b++)
          BarChartGroupData(x: b, barRods: [
            BarChartRodData(toY: counts[b].toDouble(), color: color, width: 220 / bins, borderRadius: BorderRadius.circular(3)),
          ]),
      ],
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(yInterval: niceInterval(counts.reduce(math.max).toDouble(), minStep: 1)),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => AppColors.menu,
          getTooltipItem: (g, _, rod, __) => BarTooltipItem(
            '${formatNum(lo + g.x * width)} – ${formatNum(lo + (g.x + 1) * width)}\n${rod.toY.toInt()} values',
            const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
    ));
  }

  Widget _scatter() {
    final bubble = _kind == 'bubble';
    final spots = <ScatterSpot>[];
    final owners = <int>[];
    for (final si in _visible) {
      final s = _series[si];
      final pts = s.points.isNotEmpty
          ? s.points
          : [for (var i = 0; i < s.values.length; i++) if (s.values[i] != null) [i.toDouble(), s.values[i]!]];
      for (final p in pts) {
        if (p.length < 2) continue;
        final r = bubble && p.length > 2 ? (4 + math.sqrt(p[2].abs()) * 2).clamp(4.0, 28.0) : 5.0;
        spots.add(ScatterSpot(p[0], p[1], dotPainter: FlDotCirclePainter(radius: r, color: s.color.withValues(alpha: bubble ? 0.6 : 0.9))));
        owners.add(si);
      }
    }
    if (spots.isEmpty) return const SizedBox.shrink();
    final xs = spots.map((p) => p.x), ys = spots.map((p) => p.y);
    double pad(double lo, double hi) => hi == lo ? 1 : (hi - lo) * (bubble ? 0.12 : 0.06);
    final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max), y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
    return ScatterChart(ScatterChartData(
      scatterSpots: spots,
      minX: x0 - pad(x0, x1),
      maxX: x1 + pad(x0, x1),
      minY: y0 - pad(y0, y1),
      maxY: y1 + pad(y0, y1),
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(categorical: false, xInterval: niceInterval(x1 - x0 + 2 * pad(x0, x1)), yInterval: niceInterval(y1 - y0 + 2 * pad(y0, y1))),
      scatterTouchData: ScatterTouchData(
        touchTooltipData: ScatterTouchTooltipData(
          getTooltipColor: (_) => AppColors.menu,
          getTooltipItems: (spot) {
            final idx = spots.indexOf(spot);
            final name = idx >= 0 ? _series[owners[idx]].name : '';
            return ScatterTooltipItem('$name\n(${formatNum(spot.x)}, ${formatNum(spot.y, unit: _unit)})',
                textStyle: const TextStyle(color: Colors.white, fontSize: 12));
          },
        ),
      ),
    ));
  }

  Widget _pie() {
    final donut = _kind == 'donut';
    final s = _series.isEmpty ? null : _series.first;
    if (s == null) return const SizedBox.shrink();
    final values = s.values.map((v) => v ?? 0).toList();
    final total = values.fold<double>(0, (a, b) => a + b);
    return PieChart(PieChartData(
      sectionsSpace: 2,
      centerSpaceRadius: donut ? 56 : 0,
      pieTouchData: PieTouchData(touchCallback: (event, resp) {
        if (!event.isInterestedForInteractions || resp?.touchedSection == null) {
          if (_touchedSlice != null) setState(() => _touchedSlice = null);
          return;
        }
        setState(() => _touchedSlice = resp!.touchedSection!.touchedSectionIndex);
      }),
      sections: [
        for (var i = 0; i < values.length; i++)
          if (!_hidden.contains(i))
            PieChartSectionData(
              value: values[i],
              color: seriesColor(i),
              radius: (donut ? 44.0 : 96.0) + (_touchedSlice == i ? 8 : 0),
              title: total == 0 ? '' : '${(values[i] / total * 100).toStringAsFixed(0)}%',
              titleStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black),
              showTitle: total > 0 && values[i] / total > 0.05,
            ),
      ],
    ));
  }

  Widget _radar() {
    if (_labels.length < 3) return Text('Radar needs at least 3 axes', style: _axisStyle);
    return RadarChart(RadarChartData(
      radarShape: RadarShape.polygon,
      radarBackgroundColor: Colors.transparent,
      borderData: FlBorderData(show: false),
      radarBorderData: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      gridBorderData: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      tickBorderData: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ticksTextStyle: _axisStyle.copyWith(fontSize: 9),
      titleTextStyle: AppText.caption.copyWith(color: AppColors.textSecondary),
      tickCount: 4,
      getTitle: (index, angle) => RadarChartTitle(text: _labelAt(index)),
      dataSets: [
        for (final si in _visible)
          RadarDataSet(
            dataEntries: [
              for (var i = 0; i < _labels.length; i++)
                RadarEntry(value: (i < _series[si].values.length ? _series[si].values[i] : null) ?? 0),
            ],
            fillColor: _series[si].color.withValues(alpha: 0.18),
            borderColor: _series[si].color,
            borderWidth: 2,
            entryRadius: 2.5,
          ),
      ],
    ));
  }

  Widget _candlestick() {
    final s = _series.isEmpty ? null : _series.first;
    final pts = s?.points.where((p) => p.length >= 4).toList() ?? const [];
    if (pts.isEmpty) return Text('Candlestick needs [open, high, low, close] values', style: _axisStyle);
    return CandlestickChart(CandlestickChartData(
      candlestickSpots: [
        for (var i = 0; i < pts.length; i++)
          CandlestickSpot(x: i.toDouble(), open: pts[i][0], high: pts[i][1], low: pts[i][2], close: pts[i][3]),
      ],
      gridData: _grid,
      borderData: FlBorderData(show: false),
      titlesData: _titles(
          yInterval: niceInterval(pts.map((p) => p[1]).reduce(math.max) - pts.map((p) => p[2]).reduce(math.min))),
    ));
  }

  Widget _chart() {
    switch (_kind) {
      case 'line':
      case 'multi_line':
      case 'area':
      case 'stacked_area':
      case 'step_line':
        return _lineChart();
      case 'histogram':
        return _histogram();
      case 'scatter':
      case 'bubble':
        return _scatter();
      case 'pie':
      case 'donut':
        return _pie();
      case 'radar':
        return _radar();
      case 'candlestick':
        return _candlestick();
      default: // bar, grouped_bar, stacked_bar, hbar
        return _barChart();
    }
  }

  Widget _legend() {
    final pieLike = _kind == 'pie' || _kind == 'donut';
    final entries = pieLike
        ? [for (var i = 0; i < _labels.length; i++) (i, _labels[i], seriesColor(i))]
        : [for (var i = 0; i < _series.length; i++) (i, _series[i].name, _series[i].color)];
    if (entries.length < 2 || _kind == 'histogram' || _kind == 'candlestick') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpace.lg,
        runSpacing: AppSpace.sm,
        children: [
          for (final (i, name, color) in entries)
            Tooltip(
              message: _hidden.contains(i) ? 'Show $name' : 'Hide $name',
              waitDuration: const Duration(milliseconds: 500),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: () => setState(() => _hidden.contains(i) ? _hidden.remove(i) : _hidden.add(i)),
                child: Opacity(
                  opacity: _hidden.contains(i) ? 0.35 : 1,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(name, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_series.isEmpty) return const SizedBox.shrink();
    final square = const ['pie', 'donut', 'radar'].contains(_kind);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.data['stats'] is List) ...[
          StatsBlock(data: {'items': widget.data['stats']}, embedded: true),
          const SizedBox(height: AppSpace.lg),
        ],
        WidgetPanel(
          padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.xl, AppSpace.xl, AppSpace.md),
          child: SizedBox(height: square ? 280 : 300, child: _chart()),
        ),
        _legend(),
        if (widget.data['y_label'] != null || _unit != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.sm),
            child: Text(asText(widget.data['y_label'] ?? 'Values in $_unit'),
                style: AppText.caption.copyWith(color: AppColors.textTertiary)),
          ),
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }
}

// ───────────────────────────── Heatmap ─────────────────────────────

/// Grid heatmap: rows × cols with a two-stop colour scale and hover values.
class HeatmapBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const HeatmapBlock({super.key, required this.data, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final rows = (data['rows'] as List?)?.map((e) => e.toString()).take(40).toList() ?? const <String>[];
    final cols = (data['cols'] as List?)?.map((e) => e.toString()).take(40).toList() ?? const <String>[];
    final values = (data['values'] as List?)
            ?.take(40)
            .map((r) => (r is List ? r : const []).take(40).map((v) => asDouble(v)).toList())
            .toList() ??
        const <List<double?>>[];
    final flat = values.expand((r) => r).whereType<double>();
    if (flat.isEmpty) return const SizedBox.shrink();
    final lo = flat.reduce(math.min), hi = flat.reduce(math.max);
    final unit = data['unit']?.toString();
    final hot = parseHexColor(data['color']?.toString()) ?? AppColors.accent;

    Color cell(double? v) {
      if (v == null) return Colors.white.withValues(alpha: 0.03);
      final t = hi == lo ? 1.0 : (v - lo) / (hi - lo);
      return Color.lerp(AppColors.surface, hot, 0.1 + 0.9 * t)!;
    }

    final grid = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const SizedBox(width: 90),
            for (final c in cols)
              SizedBox(
                width: 40,
                child: Text(c, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: AppColors.textTertiary, fontSize: 10)),
              ),
          ]),
          const SizedBox(height: 4),
          for (var r = 0; r < values.length; r++)
            Row(children: [
              SizedBox(
                width: 90,
                child: Text(r < rows.length ? rows[r] : '', overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: AppColors.textSecondary)),
              ),
              for (var c = 0; c < cols.length; c++)
                Tooltip(
                  message: '${r < rows.length ? rows[r] : ''} · ${cols[c]}: '
                      '${c < values[r].length && values[r][c] != null ? formatNum(values[r][c]!, unit: unit) : '—'}',
                  waitDuration: const Duration(milliseconds: 150),
                  child: Container(
                    width: 36,
                    height: 28,
                    margin: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: cell(c < values[r].length ? values[r][c] : null),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
            ]),
          const SizedBox(height: AppSpace.md),
          Row(children: [
            const SizedBox(width: 90),
            Text(formatNum(lo, unit: unit), style: AppText.caption.copyWith(color: AppColors.textTertiary)),
            const SizedBox(width: 8),
            Container(
              width: 140,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                gradient: LinearGradient(colors: [cell(lo), cell(hi)]),
              ),
            ),
            const SizedBox(width: 8),
            Text(formatNum(hi, unit: unit), style: AppText.caption.copyWith(color: AppColors.textTertiary)),
          ]),
        ],
      ),
    );
    if (embedded) return grid;
    return WidgetFrame(title: data['title']?.toString(), subtitle: data['subtitle']?.toString(), child: grid);
  }
}

// ───────────────────────────── Treemap ─────────────────────────────

/// Squarified treemap: area ∝ value, hover shows value and share.
class TreemapBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const TreemapBlock({super.key, required this.data, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final items = asMapList(data['items'], max: 60)
        .map((i) => (label: asText(i['label']), value: asDouble(i['value']) ?? 0))
        .where((i) => i.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (items.isEmpty) return const SizedBox.shrink();
    final total = items.fold<double>(0, (a, b) => a + b.value);
    final unit = data['unit']?.toString();

    final map = SizedBox(
      height: 320,
      child: LayoutBuilder(builder: (context, c) {
        final rects = _squarify(items.map((i) => i.value / total * c.maxWidth * c.maxHeight).toList(),
            Rect.fromLTWH(0, 0, c.maxWidth, c.maxHeight));
        return Stack(children: [
          for (var i = 0; i < rects.length; i++)
            Positioned.fromRect(
              rect: rects[i].deflate(2),
              child: Tooltip(
                message: '${items[i].label}: ${formatNum(items[i].value, unit: unit)} '
                    '(${(items[i].value / total * 100).toStringAsFixed(1)}%)',
                waitDuration: const Duration(milliseconds: 150),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: seriesColor(i).withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: rects[i].width > 60 && rects[i].height > 34
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 12)),
                            Text(formatNum(items[i].value, unit: unit),
                                style: const TextStyle(color: Colors.black87, fontSize: 11)),
                          ],
                        )
                      : null,
                ),
              ),
            ),
        ]);
      }),
    );
    if (embedded) return map;
    return WidgetFrame(title: data['title']?.toString(), subtitle: data['subtitle']?.toString(), child: map);
  }

  /// Squarified treemap layout (Bruls et al.) over pre-scaled areas, largest first.
  static List<Rect> _squarify(List<double> areas, Rect bounds) {
    final out = <Rect>[];
    var rect = bounds;
    var remaining = List<double>.of(areas);
    while (remaining.isNotEmpty) {
      final short = math.min(rect.width, rect.height);
      var row = <double>[remaining.first];
      var i = 1;
      double worst(List<double> r) {
        final s = r.fold<double>(0, (a, b) => a + b);
        final mx = r.reduce(math.max), mn = r.reduce(math.min);
        return math.max(short * short * mx / (s * s), (s * s) / (short * short * mn));
      }

      while (i < remaining.length && worst([...row, remaining[i]]) <= worst(row)) {
        row.add(remaining[i]);
        i++;
      }
      final sum = row.fold<double>(0, (a, b) => a + b);
      final horizontal = rect.width >= rect.height;
      final thickness = sum / short;
      var offset = 0.0;
      for (final a in row) {
        final len = a / thickness;
        out.add(horizontal
            ? Rect.fromLTWH(rect.left, rect.top + offset, thickness, len)
            : Rect.fromLTWH(rect.left + offset, rect.top, len, thickness));
        offset += len;
      }
      rect = horizontal
          ? Rect.fromLTWH(rect.left + thickness, rect.top, math.max(0, rect.width - thickness), rect.height)
          : Rect.fromLTWH(rect.left, rect.top + thickness, rect.width, math.max(0, rect.height - thickness));
      remaining = remaining.sublist(i);
    }
    return out;
  }
}

// ───────────────────────────── Gauge ─────────────────────────────

/// Radial gauge / progress ring with optional target marker.
class GaugeBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const GaugeBlock({super.key, required this.data, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final min = asDouble(data['min']) ?? 0;
    final max = asDouble(data['max']) ?? 100;
    final value = (asDouble(data['value']) ?? 0).clamp(min, max);
    final target = asDouble(data['target']);
    final unit = data['unit']?.toString();
    final color = parseHexColor(data['color']?.toString()) ?? AppColors.accent;
    final gauge = Center(
      child: SizedBox(
        width: 240,
        height: 160,
        child: CustomPaint(
          painter: _GaugePainter(
            fraction: max == min ? 0 : (value - min) / (max - min),
            target: target == null || max == min ? null : ((target - min) / (max - min)).clamp(0.0, 1.0),
            color: color,
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 64),
            child: Column(
              children: [
                Text(formatNum(value, unit: unit), style: const TextStyle(fontSize: 32, color: Colors.white, fontWeight: FontWeight.w300)),
                Text(asText(data['label']), style: AppText.caption.copyWith(color: AppColors.textSecondary)),
              ],
            ),
          ),
        ),
      ),
    );
    if (embedded) return gauge;
    return WidgetFrame(title: data['title']?.toString(), subtitle: data['subtitle']?.toString(), child: gauge);
  }
}

class _GaugePainter extends CustomPainter {
  final double fraction;
  final double? target;
  final Color color;
  _GaugePainter({required this.fraction, required this.target, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 10);
    final radius = math.min(size.width / 2, size.height) - 12;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawArc(rect, math.pi, math.pi, false, track);
    canvas.drawArc(rect, math.pi, math.pi * fraction.clamp(0.0, 1.0), false, track..color = color);
    if (target != null) {
      final a = math.pi + math.pi * target!;
      final p1 = center + Offset(math.cos(a), math.sin(a)) * (radius - 12);
      final p2 = center + Offset(math.cos(a), math.sin(a)) * (radius + 12);
      canvas.drawLine(p1, p2, Paint()
        ..color = Colors.white
        ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.fraction != fraction || old.target != target || old.color != color;
}
