import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Match score card. Cricket: per-team score tiles (runs/wickets, overs, run rate, target) and,
/// when real over-by-over data is supplied, a worm chart (cumulative runs, wicket falls in red)
/// and an over "Manhattan" (runs per over), with a death-overs focus. Other sports: score tiles.
///
/// JSON: {title, subtitle?, result?, status?, teams:[{name, runs?, wickets?, overs?, crr?, target?, score?}],
///        overs?: {"<team name>": [runs in over 1, over 2, …]}, wickets?: {"<team name>": [over of each wicket]}}
class MatchBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const MatchBlock({super.key, required this.data, this.embedded = false});

  @override
  State<MatchBlock> createState() => _MatchBlockState();
}

const _teamColors = [Color(0xFFA5B4FC), Color(0xFF8CC8FF)];
const _wicketColor = Color(0xFFFF5252);

class _MatchBlockState extends State<MatchBlock> {
  bool _manhattan = false;
  bool _death = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final teams = asMapList(d['teams'], max: 2);
    final overs = d['overs'] is Map ? Map<String, dynamic>.from(d['overs']) : const <String, dynamic>{};
    final wkts = d['wickets'] is Map ? Map<String, dynamic>.from(d['wickets']) : const <String, dynamic>{};
    List<double> runsFor(String team) => [
          for (final v in (overs[team] is List ? overs[team] as List : const [])) (v is num ? v.toDouble() : double.tryParse('$v') ?? 0),
        ];
    final series = [for (final t in teams) runsFor(asText(t['name']))];
    final hasOvers = series.any((s) => s.isNotEmpty);
    final result = asText(d['result'] ?? d['status']);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.pill)),
              child: Text(result, style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        Row(
          children: [
            for (var i = 0; i < teams.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpace.md),
              Expanded(child: _TeamTile(team: teams[i], color: _teamColors[i % 2])),
            ],
          ],
        ),
        if (hasOvers) ...[
          const SizedBox(height: AppSpace.md),
          WidgetPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _Toggle(
                      options: const ['Worm chart', 'Over Manhattan'],
                      selected: _manhattan ? 1 : 0,
                      onTap: (i) => setState(() => _manhattan = i == 1),
                    ),
                    const Spacer(),
                    OutlinedButton(
                      onPressed: () => setState(() => _death = !_death),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: _death ? AppColors.accentSoft : Colors.transparent,
                        side: BorderSide(color: _death ? AppColors.accent : AppColors.borderStrong),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                      ),
                      child: Text(_deathLabel(series)),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                SizedBox(
                  height: 260,
                  child: _manhattan ? _manhattanChart(teams, series) : _wormChart(teams, series, wkts),
                ),
                const SizedBox(height: AppSpace.md),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpace.lg,
                  children: [
                    for (var i = 0; i < teams.length; i++)
                      _legend(_teamColors[i % 2], '${asText(teams[i]['name'])} (${_scoreText(teams[i])})'),
                    if (!_manhattan && wkts.isNotEmpty) _legend(_wicketColor, 'Wicket fall'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: d['title']?.toString(), subtitle: d['subtitle']?.toString(), child: content);
  }

  int _totalOvers(List<List<double>> series) => series.fold<int>(0, (m, s) => math.max(m, s.length));

  /// T20: overs 15-20, ODI: 40-50, otherwise the last quarter.
  (int, int) _deathRange(List<List<double>> series) {
    final n = _totalOvers(series);
    if (n <= 20) return (math.max(1, n - 5), n);
    if (n <= 50) return (math.max(1, n - 10), n);
    return ((n * 0.75).ceil(), n);
  }

  String _deathLabel(List<List<double>> series) {
    final (a, b) = _deathRange(series);
    return _death ? 'Show all overs' : 'Focus death overs ($a-$b)';
  }

  static String _scoreText(Map<String, dynamic> t) {
    if (t['runs'] != null) return '${asText(t['runs'])}${t['wickets'] != null ? '/${asText(t['wickets'])}' : ''}';
    return asText(t['score']);
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(t, style: AppText.caption.copyWith(color: AppColors.textSecondary, fontStyle: FontStyle.italic)),
      ]);

  FlTitlesData _titles(double yInterval, int lo, int hi) {
    final axis = TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppColors.textTertiary);
    final step = math.max(1, ((hi - lo) / 4).ceil());
    return FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 38,
          interval: yInterval,
          getTitlesWidget: (v, meta) => onAxisGrid(v, meta.appliedInterval)
              ? SideTitleWidget(meta: meta, child: Text(formatNum(v), style: axis))
              : const SizedBox.shrink(),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 34,
          interval: 1,
          getTitlesWidget: (v, meta) {
            final o = v.round();
            if (o < lo || o > hi || (o != hi && (o - lo) % step != 0 && o != lo)) return const SizedBox.shrink();
            return SideTitleWidget(meta: meta, angle: -0.6, child: Text('Ov $o', style: axis));
          },
        ),
      ),
    );
  }

  Widget _wormChart(List<Map<String, dynamic>> teams, List<List<double>> series, Map<String, dynamic> wkts) {
    final (dLo, dHi) = _deathRange(series);
    final lo = _death ? dLo : 1, hi = _death ? dHi : _totalOvers(series);
    final cum = [
      for (final s in series)
        () {
          var total = 0.0;
          return [for (final r in s) total += r];
        }(),
    ];
    double maxY = 1, minY = double.infinity;
    for (final c in cum) {
      for (var o = lo; o <= math.min(hi, c.length); o++) {
        maxY = math.max(maxY, c[o - 1]);
        minY = math.min(minY, c[o - 1]);
      }
    }
    if (!_death || !minY.isFinite) minY = 0;
    final interval = niceInterval(maxY - minY, ticks: 5);
    return LineChart(
      LineChartData(
        minX: lo.toDouble(),
        maxX: hi.toDouble(),
        minY: _death ? (minY / interval).floor() * interval : 0,
        maxY: (maxY / interval).ceil() * interval,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1),
        ),
        titlesData: _titles(interval, lo, hi),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.menu,
            getTooltipItems: (items) => [
              for (final it in items)
                LineTooltipItem(
                  '${asText(teams[it.barIndex]['name'])}: ${formatNum(it.y)} after ${it.x.round()} ov',
                  TextStyle(color: _teamColors[it.barIndex % 2], fontSize: 12, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
        lineBarsData: [
          for (var t = 0; t < cum.length; t++)
            () {
              final wicketOvers = {
                for (final w in (wkts[asText(teams[t]['name'])] is List ? wkts[asText(teams[t]['name'])] as List : const []))
                  (w is num ? w.toDouble() : double.tryParse('$w') ?? 0).ceil(),
              };
              return LineChartBarData(
                spots: [
                  for (var o = lo; o <= math.min(hi, cum[t].length); o++) FlSpot(o.toDouble(), cum[t][o - 1]),
                ],
                color: _teamColors[t % 2],
                barWidth: 2.4,
                dotData: FlDotData(
                  getDotPainter: (spot, _, __, ___) => wicketOvers.contains(spot.x.round())
                      ? FlDotCirclePainter(radius: 6, color: _wicketColor, strokeWidth: 0)
                      : FlDotCirclePainter(radius: 3.5, color: const Color(0xFF1A1A1C), strokeWidth: 2, strokeColor: _teamColors[t % 2]),
                ),
              );
            }(),
        ],
      ),
      duration: AppMotion.medium,
    );
  }

  Widget _manhattanChart(List<Map<String, dynamic>> teams, List<List<double>> series) {
    final (dLo, dHi) = _deathRange(series);
    final lo = _death ? dLo : 1, hi = _death ? dHi : _totalOvers(series);
    var maxY = 1.0;
    for (final s in series) {
      for (var o = lo; o <= math.min(hi, s.length); o++) {
        maxY = math.max(maxY, s[o - 1]);
      }
    }
    final interval = niceInterval(maxY, ticks: 4);
    final barW = math.max(3.0, math.min(10.0, 260 / (hi - lo + 1)));
    return BarChart(
      BarChartData(
        maxY: (maxY / interval).ceil() * interval,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1),
        ),
        titlesData: _titles(interval, lo, hi),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => AppColors.menu,
            getTooltipItem: (g, _, rod, rodIndex) => BarTooltipItem(
              '${asText(teams[rodIndex]['name'])}\nOver ${g.x}: ${formatNum(rod.toY)} runs',
              TextStyle(color: _teamColors[rodIndex % 2], fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        barGroups: [
          for (var o = lo; o <= hi; o++)
            BarChartGroupData(x: o, barsSpace: 2, barRods: [
              for (var t = 0; t < series.length; t++)
                BarChartRodData(
                  toY: o <= series[t].length ? series[t][o - 1] : 0,
                  width: barW,
                  color: _teamColors[t % 2],
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                ),
            ]),
        ],
      ),
      duration: AppMotion.medium,
    );
  }
}

class _TeamTile extends StatelessWidget {
  final Map<String, dynamic> team;
  final Color color;
  const _TeamTile({required this.team, required this.color});

  @override
  Widget build(BuildContext context) {
    final hasRuns = team['runs'] != null;
    final extra = [
      if (team['crr'] != null) 'CRR: ${asText(team['crr'])}',
      if (team['target'] != null) 'Target: ${asText(team['target'])}',
    ].join('  ·  ');
    return WidgetPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(asText(team['name']), style: AppText.body.copyWith(fontWeight: FontWeight.w500))),
              if (team['overs'] != null)
                Text('${asText(team['overs'])} ov',
                    style: AppText.caption.copyWith(fontFamily: 'monospace', fontStyle: FontStyle.italic, color: AppColors.textSecondary)),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: hasRuns ? asText(team['runs']) : asText(team['score'], '—'),
                style: const TextStyle(fontSize: 34, color: Colors.white, fontWeight: FontWeight.w300),
              ),
              if (hasRuns && team['wickets'] != null)
                TextSpan(
                  text: '/${asText(team['wickets'])}',
                  style: TextStyle(fontSize: 22, color: Colors.white.withValues(alpha: 0.5), fontWeight: FontWeight.w300),
                ),
            ]),
          ),
          if (extra.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(extra, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
          ],
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  final List<String> options;
  final int selected;
  final ValueChanged<int> onTap;
  const _Toggle({required this.options, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.lg)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => onTap(i),
              child: AnimatedContainer(
                duration: AppMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                decoration: BoxDecoration(
                  color: i == selected ? AppColors.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Text(options[i],
                    style: AppText.bodySmall.copyWith(
                        color: i == selected ? Colors.white : AppColors.textSecondary,
                        fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500)),
              ),
            ),
        ],
      ),
    );
  }
}
