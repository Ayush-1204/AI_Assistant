import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Shared chrome for every interactive chat widget: rounded raised card, title/subtitle,
/// optional trailing action, consistent padding.
class WidgetFrame extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const WidgetFrame({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.xl),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: AppBlur.card, sigmaY: AppBlur.card),
          child: Container(
            width: double.infinity,
            padding: padding,
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null || trailing != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (title != null)
                              Text(title!, style: AppText.sectionTitle.copyWith(fontWeight: FontWeight.w500, fontSize: 20)),
                            if (subtitle != null) ...[
                              const SizedBox(height: 4),
                              Text(subtitle!, style: AppText.bodySmall.copyWith(color: AppColors.textSecondary)),
                            ],
                          ],
                        ),
                      ),
                      if (trailing != null) trailing!,
                    ],
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Inner rounded panel used inside frames (stat tiles, plot areas, slider boxes).
class WidgetPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const WidgetPanel({super.key, required this.child, this.padding = const EdgeInsets.all(AppSpace.lg)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

/// Shown while a widget block is still streaming in (JSON incomplete).
class GeneratingWidgetPlaceholder extends StatelessWidget {
  const GeneratingWidgetPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 720),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl, vertical: AppSpace.lg),
        decoration: BoxDecoration(
          color: AppColors.surfaceRaised,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Generating interactive visual…', style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Structuring the data. This can take a moment.',
                      style: AppText.caption.copyWith(color: AppColors.textTertiary, fontStyle: FontStyle.italic)),
                ],
              ),
            ),
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

/// Palette for chart series: accent first, then distinct hues that read well on black.
const List<Color> kSeriesPalette = [
  Color(0xFF7B8CDE), // accent
  Color(0xFF4ADE80), // green
  Color(0xFFF59E0B), // amber
  Color(0xFF38BDF8), // sky
  Color(0xFFF472B6), // pink
  Color(0xFFA78BFA), // violet
  Color(0xFF2DD4BF), // teal
  Color(0xFFF87171), // red
  Color(0xFFFACC15), // yellow
  Color(0xFF94A3B8), // slate
  Color(0xFFFB923C), // orange
  Color(0xFF34D399), // emerald
];

Color seriesColor(int i, [String? hex]) {
  final parsed = parseHexColor(hex);
  return parsed ?? kSeriesPalette[i % kSeriesPalette.length];
}

Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  var h = hex.trim().replaceFirst('#', '');
  if (h.length == 6) h = 'FF$h';
  if (h.length != 8) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(v);
}

/// Compact human number formatting for axes and tooltips (1.2k, 3.4M).
String formatNum(num v, {String? unit}) {
  final a = v.abs();
  String compact(double x) => x.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), ''); // 100.0k → 100k
  String s;
  if (a >= 1e9) {
    s = '${compact(v / 1e9)}B';
  } else if (a >= 1e6) {
    s = '${compact(v / 1e6)}M';
  } else if (a >= 1e4) {
    s = '${compact(v / 1e3)}k';
  } else if (v == v.roundToDouble()) {
    s = v.toInt().toString();
  } else {
    // Up to 3 decimals below 1, 2 above, without trailing zeros (0.500 → 0.5)
    s = v.toStringAsFixed(a < 1 ? 3 : 2).replaceFirst(RegExp(r'\.?0+$'), '');
  }
  if (unit == null || unit.isEmpty) return s;
  // Currency-like units go in front, everything else after
  return const ['\$', '₹', '€', '£', '¥'].contains(unit) ? '$unit$s' : '$s $unit';
}

/// "Nice" axis step (1, 2 or 5 × 10ⁿ) giving about [ticks] labels over [range].
double niceInterval(double range, {int ticks = 5, double? minStep}) {
  if (!range.isFinite || range <= 0) return 1;
  final raw = range / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final norm = raw / mag;
  final step = (norm < 1.5 ? 1 : norm < 3.5 ? 2 : norm < 7.5 ? 5 : 10) * mag;
  return minStep != null && step < minStep ? minStep : step;
}

/// True when [value] sits on the axis grid — used to hide fl_chart's extra min/max edge labels
/// (e.g. "$27" squeezed above "$25").
bool onAxisGrid(double value, double interval) {
  if (interval <= 0) return true;
  final q = value / interval;
  return (q - q.roundToDouble()).abs() < 1e-6;
}

double? asDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.replaceAll(',', ''));
  return null;
}

String asText(dynamic v, [String fallback = '']) => v == null ? fallback : v.toString();

List<Map<String, dynamic>> asMapList(dynamic v, {int max = 500}) {
  if (v is! List) return const [];
  return v.whereType<Map>().take(max).map((m) => Map<String, dynamic>.from(m)).toList();
}
