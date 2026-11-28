import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../providers/auth_provider.dart';
import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Stock card with LIVE data: the model only names the symbols; prices, volume, 52-week range
/// and fundamentals come from /market/stock (Yahoo Finance). SMA 20 / SMA 50 / RSI(14) are
/// computed here. Ticker chips, overlay toggles and 10D…1Y ranges.
///
/// JSON: {symbols:["NVDA","AAPL"] | symbol, title?, range?: "10D"|"1M"|"3M"|"6M"|"1Y"}
class StockBlock extends ConsumerStatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const StockBlock({super.key, required this.data, this.embedded = false});

  @override
  ConsumerState<StockBlock> createState() => _StockBlockState();
}

const _ranges = {'10D': 10, '1M': 22, '3M': 64, '6M': 128, '1Y': 260};
const _priceColor = Color(0xFF8CC8FF);
const _sma20Color = Color(0xFFFCD34D);
const _sma50Color = Color(0xFFA5B4FC);

class _StockBlockState extends ConsumerState<StockBlock> {
  late final List<String> _symbols;
  int _active = 0;
  String _range = '1M';
  bool _sma20 = true, _sma50 = true, _volume = true;
  final Map<String, Future<Map<String, dynamic>>> _futures = {};

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    final list = <String>[
      for (final s in (d['symbols'] is List ? d['symbols'] as List : const [])) s.toString().trim().toUpperCase(),
      if (d['symbol'] != null) asText(d['symbol']).trim().toUpperCase(),
    ].where((s) => s.isNotEmpty).toSet().take(5).toList();
    _symbols = list;
    final r = asText(d['range']).toUpperCase();
    if (_ranges.containsKey(r)) _range = r;
  }

  Future<Map<String, dynamic>> _load(String symbol) =>
      _futures.putIfAbsent(symbol, () => ref.read(apiClientProvider).fetchStock(symbol));

  @override
  Widget build(BuildContext context) {
    if (_symbols.isEmpty) return Text('No ticker given', style: AppText.caption.copyWith(color: AppColors.textTertiary));
    final symbol = _symbols[_active.clamp(0, _symbols.length - 1)];
    final content = FutureBuilder<Map<String, dynamic>>(
      key: ValueKey(symbol),
      future: _load(symbol),
      builder: (context, snap) {
        if (snap.hasError) {
          return WidgetPanel(
            child: Row(children: [
              const Icon(Icons.error_outline, color: AppColors.danger, size: 18),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text("Couldn't load $symbol — ${snap.error.toString().replaceFirst('Exception: ', '')}",
                    style: AppText.bodySmall.copyWith(color: AppColors.textSecondary)),
              ),
            ]),
          );
        }
        if (!snap.hasData) {
          return const WidgetPanel(
            child: SizedBox(height: 260, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white54))),
          );
        }
        return _card(snap.data!);
      },
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }

  static List<double?> _sma(List<double> v, int n) => [
        for (var i = 0; i < v.length; i++) i + 1 < n ? null : v.sublist(i + 1 - n, i + 1).reduce((a, b) => a + b) / n,
      ];

  static double? _rsi(List<double> v, [int n = 14]) {
    if (v.length <= n) return null;
    var gain = 0.0, loss = 0.0;
    for (var i = 1; i <= n; i++) {
      final d = v[i] - v[i - 1];
      d >= 0 ? gain += d : loss -= d;
    }
    gain /= n;
    loss /= n;
    for (var i = n + 1; i < v.length; i++) {
      final d = v[i] - v[i - 1];
      gain = (gain * (n - 1) + math.max(d, 0)) / n;
      loss = (loss * (n - 1) + math.max(-d, 0)) / n;
    }
    if (loss == 0) return 100;
    return 100 - 100 / (1 + gain / loss);
  }

  static String _cur(String? code) =>
      const {'USD': r'$', 'INR': '₹', 'EUR': '€', 'GBP': '£', 'JPY': '¥', 'CNY': '¥', 'HKD': r'HK$'}[code] ?? (code == null ? '' : '$code ');

  Widget _card(Map<String, dynamic> d) {
    final pts = (d['points'] as List? ?? const []).cast<Map>();
    final closes = [for (final p in pts) (p['close'] as num).toDouble()];
    final volumes = [for (final p in pts) (p['volume'] as num? ?? 0).toDouble()];
    final times = [for (final p in pts) DateTime.fromMillisecondsSinceEpoch(((p['t'] as num) * 1000).toInt())];
    final sma20 = _sma(closes, 20), sma50 = _sma(closes, 50);
    final n = math.min(_ranges[_range]!, closes.length);
    final start = closes.length - n;
    final cur = _cur(d['currency'] as String?);
    final rsi = _rsi(closes);
    final f = Map<String, dynamic>.from(d['fundamentals'] as Map? ?? const {});
    final price = (d['price'] as num?)?.toDouble() ?? (closes.isNotEmpty ? closes.last : 0);
    final first = n > 0 ? closes[start] : price;
    final change = first == 0 ? 0.0 : (price - first) / first * 100;

    final tiles = <(String, String)>[
      if (f['market_cap'] != null) ('Market cap', '$cur${f['market_cap']}'),
      if (f['pe'] != null) ('P/E (TTM)', '${f['pe']}x'),
      if (f['forward_pe'] != null) ('Forward P/E', '${f['forward_pe']}x'),
      if (f['gross_margin'] != null) ('Gross margin', '${f['gross_margin']}'),
    ];
    if (tiles.isEmpty) {
      // Indices / funds: show price stats instead of fundamentals.
      tiles.addAll([
        ('Last', '$cur${formatNum(price)}'),
        ('$_range change', '${change >= 0 ? '+' : ''}${change.toStringAsFixed(2)}%'),
        ('52W high', '$cur${formatNum((d['high_52w'] as num?) ?? 0)}'),
        ('52W low', '$cur${formatNum((d['low_52w'] as num?) ?? 0)}'),
      ]);
    }

    final (rsiLabel, rsiColor) = rsi == null
        ? ('—', AppColors.textTertiary)
        : rsi >= 70
            ? ('Overbought', const Color(0xFFF87171))
            : rsi >= 60
                ? ('Mildly overbought', const Color(0xFFFCD34D))
                : rsi <= 30
                    ? ('Oversold', const Color(0xFF4ADE80))
                    : rsi <= 40
                        ? ('Mildly oversold', const Color(0xFF86EFAC))
                        : ('Neutral', Colors.white70);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WidgetPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpace.sm,
                          children: [
                            Text(asText(d['name']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500, color: Colors.white)),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.sm)),
                              child: Text(asText(d['symbol']), style: AppText.caption.copyWith(fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$cur${formatNum(price)}  ·  ${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(2)}% ($_range)  ·  '
                          '52-week $cur${formatNum((d['low_52w'] as num?) ?? 0)} – $cur${formatNum((d['high_52w'] as num?) ?? 0)}',
                          style: AppText.caption.copyWith(
                              color: change >= 0 ? const Color(0xFF86EFAC) : const Color(0xFFFCA5A5), fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                  Tooltip(
                    message: 'Relative Strength Index (14 days)',
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.pill)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(width: 7, height: 7, decoration: BoxDecoration(color: rsiColor, shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text('RSI ${rsi == null ? '—' : rsi.toStringAsFixed(0)} ($rsiLabel)',
                            style: AppText.caption.copyWith(fontFamily: 'monospace')),
                      ]),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                children: [
                  for (var k = 0; k < tiles.length; k++) ...[
                    if (k > 0) const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(AppSpace.md),
                        decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.lg)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tiles[k].$1, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                            const SizedBox(height: 4),
                            Text(tiles[k].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 17, fontFamily: 'monospace', color: Colors.white)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.sm,
                children: [
                  if (_symbols.length > 1)
                    _Segmented(
                      options: _symbols,
                      selected: {_symbols[_active]},
                      onTap: (s) => setState(() => _active = _symbols.indexOf(s)),
                    ),
                  _Segmented(
                    options: const ['SMA 20', 'SMA 50', 'Volume'],
                    selected: {if (_sma20) 'SMA 20', if (_sma50) 'SMA 50', if (_volume) 'Volume'},
                    toggles: true,
                    onTap: (s) => setState(() {
                      if (s == 'SMA 20') _sma20 = !_sma20;
                      if (s == 'SMA 50') _sma50 = !_sma50;
                      if (s == 'Volume') _volume = !_volume;
                    }),
                  ),
                  _Segmented(options: _ranges.keys.toList(), selected: {_range}, onTap: (s) => setState(() => _range = s)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.xl, AppSpace.sm, AppSpace.md),
          child: Column(
            children: [
              SizedBox(height: 240, child: _priceChart(closes, sma20, sma50, times, start, cur)),
              if (_volume) ...[
                const SizedBox(height: AppSpace.md),
                SizedBox(height: 90, child: _volumeChart(volumes, times, start)),
              ],
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.lg,
                alignment: WrapAlignment.center,
                children: [
                  _legend(_priceColor, 'Close price'),
                  if (_sma20) _legend(_sma20Color, 'SMA 20'),
                  if (_sma50) _legend(_sma50Color, 'SMA 50'),
                  if (_volume) _legend(_priceColor.withValues(alpha: 0.6), 'Volume'),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(t, style: AppText.caption.copyWith(color: AppColors.textSecondary, fontStyle: FontStyle.italic)),
      ]);

  Widget _bottomTitle(double v, TitleMeta meta, List<DateTime> times, int start, int n) {
    final i = v.round();
    final step = math.max(1, (n / 6).ceil());
    if (i < 0 || i >= n || i % step != 0) return const SizedBox.shrink();
    return SideTitleWidget(
      meta: meta,
      child: Text(DateFormat(n > 130 ? 'MMM' : 'd MMM').format(times[start + i]),
          style: TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppColors.textTertiary)),
    );
  }

  Widget _priceChart(List<double> closes, List<double?> s20, List<double?> s50, List<DateTime> times, int start, String cur) {
    final n = closes.length - start;
    List<FlSpot> spots(List<double?> v) => [
          for (var i = 0; i < n; i++) v[start + i] == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), v[start + i]!),
        ];
    final shown = [
      ...closes.sublist(start),
      if (_sma20) ...s20.sublist(start).whereType<double>(),
      if (_sma50) ...s50.sublist(start).whereType<double>(),
    ];
    final lo = shown.reduce(math.min), hi = shown.reduce(math.max);
    final pad = (hi - lo) * 0.08 + 0.01;
    final interval = niceInterval(hi - lo + 2 * pad, ticks: 4);
    return LineChart(
      LineChartData(
        minY: lo - pad,
        maxY: hi + pad,
        minX: 0,
        maxX: (n - 1).toDouble(),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              interval: interval,
              getTitlesWidget: (v, meta) => onAxisGrid(v, meta.appliedInterval)
                  ? SideTitleWidget(
                      meta: meta,
                      child: Text('$cur${formatNum(v)}',
                          style: TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: AppColors.textTertiary, fontStyle: FontStyle.italic)))
                  : const SizedBox.shrink(),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: 1,
              getTitlesWidget: (v, meta) => _bottomTitle(v, meta, times, start, n),
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.menu,
            getTooltipItems: (items) => [
              for (final it in items)
                LineTooltipItem(
                  '${it.barIndex == 0 ? '${DateFormat('d MMM y').format(times[start + it.x.round()])}\n' : ''}'
                  '${it.barIndex == 0 ? 'Close' : (it.bar.color == _sma20Color ? 'SMA 20' : 'SMA 50')}: $cur${formatNum(it.y)}',
                  TextStyle(color: it.bar.color ?? Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots(closes),
            color: _priceColor,
            barWidth: 2.4,
            isCurved: true,
            curveSmoothness: 0.15,
            preventCurveOverShooting: true,
            dotData: FlDotData(
              show: n <= 40,
              getDotPainter: (_, __, ___, ____) =>
                  FlDotCirclePainter(radius: 3, color: Colors.white, strokeWidth: 2, strokeColor: _priceColor),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_priceColor.withValues(alpha: 0.18), _priceColor.withValues(alpha: 0.0)],
              ),
            ),
          ),
          if (_sma20)
            LineChartBarData(spots: spots(s20), color: _sma20Color, barWidth: 1.6, dashArray: [6, 4], dotData: const FlDotData(show: false)),
          if (_sma50)
            LineChartBarData(spots: spots(s50), color: _sma50Color, barWidth: 1.6, dashArray: [2, 3], dotData: const FlDotData(show: false)),
        ],
      ),
      duration: AppMotion.medium,
    );
  }

  Widget _volumeChart(List<double> volumes, List<DateTime> times, int start) {
    final n = volumes.length - start;
    final maxV = volumes.sublist(start).fold<double>(0, math.max);
    return BarChart(
      BarChartData(
        maxY: maxV * 1.15 + 1,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.06), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 56,
              interval: niceInterval(maxV * 1.15 + 1, ticks: 2),
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(formatNum(v), style: TextStyle(fontSize: 10, fontFamily: 'monospace', color: AppColors.textTertiary)),
              ),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => AppColors.menu,
            getTooltipItem: (g, _, rod, __) => BarTooltipItem(
              '${DateFormat('d MMM').format(times[start + g.x])}\nVol ${formatNum(rod.toY)}',
              const TextStyle(color: Colors.white, fontSize: 11.5),
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < n; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: volumes[start + i],
                width: math.max(2, math.min(14, 520 / n)),
                color: _priceColor.withValues(alpha: 0.75),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
              ),
            ]),
        ],
      ),
      duration: AppMotion.medium,
    );
  }
}

/// Pill segmented control (single select, or independent toggles).
class _Segmented extends StatelessWidget {
  final List<String> options;
  final Set<String> selected;
  final bool toggles;
  final ValueChanged<String> onTap;
  const _Segmented({required this.options, required this.selected, required this.onTap, this.toggles = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in options)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                onTap: () => onTap(o),
                child: AnimatedContainer(
                  duration: AppMotion.fast,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: selected.contains(o) ? (toggles ? const Color(0xFF1E2F7A) : AppColors.surface) : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(
                        color: selected.contains(o) && !toggles ? Colors.white.withValues(alpha: 0.8) : Colors.transparent),
                  ),
                  child: Text(o,
                      style: AppText.bodySmall.copyWith(
                          color: selected.contains(o) ? Colors.white : AppColors.textSecondary,
                          fontWeight: selected.contains(o) ? FontWeight.w600 : FontWeight.w500)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
