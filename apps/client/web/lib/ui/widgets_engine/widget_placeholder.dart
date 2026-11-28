import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'widget_tokens.dart';

/// Shown in place of a ```widget:<type> block while its JSON is still being generated.
/// A shimmering skeleton shaped like the widget that is coming (bars for charts, a moving curve
/// for formula plots, option pills for quizzes, rows for lists), so the raw JSON is never shown.
class GeneratingWidgetPlaceholder extends StatefulWidget {
  final String? type;
  const GeneratingWidgetPlaceholder({super.key, this.type});

  @override
  State<GeneratingWidgetPlaceholder> createState() => _GeneratingWidgetPlaceholderState();
}

class _GeneratingWidgetPlaceholderState extends State<GeneratingWidgetPlaceholder>
    with SingleTickerProviderStateMixin {
  // Same 1400 ms loop as the existing skeleton pulse cards.
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  static const _labels = {
    'quiz': ('quiz', Icons.quiz_outlined),
    'chart': ('chart', Icons.bar_chart_rounded),
    'function_plot': ('interactive plot', Icons.show_chart_rounded),
    'checklist': ('checklist', Icons.checklist_rounded),
    'steps': ('step-by-step guide', Icons.format_list_numbered_rounded),
    'timeline': ('timeline', Icons.timeline_rounded),
    'stats': ('stats', Icons.insights_rounded),
    'heatmap': ('heatmap', Icons.grid_on_rounded),
    'treemap': ('treemap', Icons.dashboard_rounded),
    'gauge': ('gauge', Icons.speed_rounded),
    'tabs': ('interactive card', Icons.tab_rounded),
    'suggestions': ('suggestions', Icons.lightbulb_outline_rounded),
    'network': ('network graph', Icons.hub_outlined),
    'flowchart': ('flowchart', Icons.account_tree_outlined),
    'pipeline': ('system diagram', Icons.linear_scale_rounded),
    'sankey': ('flow diagram', Icons.waterfall_chart_rounded),
    'surface3d': ('3D surface', Icons.landscape_outlined),
    'molecule3d': ('3D model', Icons.bubble_chart_outlined),
    'stock': ('stock chart', Icons.candlestick_chart_outlined),
    'match': ('scorecard', Icons.sports_cricket_outlined),
  };

  @override
  Widget build(BuildContext context) {
    final type = widget.type ?? '';
    final (label, icon) = _labels[type] ?? ('interactive visual', Icons.auto_awesome);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 720),
        padding: const EdgeInsets.all(AppSpace.xl),
        decoration: BoxDecoration(
          color: AppColors.surfaceRaised,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(color: AppColors.border),
        ),
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value;
            final glow = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.accent, AppColors.accent.withValues(alpha: 0.45)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.25 + 0.3 * glow),
                            blurRadius: 10 + 10 * glow,
                          ),
                        ],
                      ),
                      child: Icon(icon, size: 18, color: Colors.white),
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Building your $label${_dots(t)}',
                              style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text('Generating an interactive visual',
                              style: AppText.caption.copyWith(color: AppColors.textTertiary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.xl),
                _Shimmer(t: t, child: SizedBox(height: 132, child: _skeleton(type, t))),
              ],
            );
          },
        ),
      ),
    );
  }

  String _dots(double t) => '.' * (1 + (t * 3).floor() % 3);

  Widget _skeleton(String type, double t) {
    switch (type) {
      case 'chart':
      case 'stats':
      case 'heatmap':
      case 'treemap':
      case 'gauge':
      case 'stock':
      case 'match':
      case 'sankey':
        return _Bars(t: t);
      case 'function_plot':
      case 'surface3d':
        return CustomPaint(painter: _WavePainter(t), size: Size.infinite);
      case 'quiz':
        return const _QuizSkeleton();
      default:
        return const _RowsSkeleton();
    }
  }
}

/// Moving highlight across the skeleton.
class _Shimmer extends StatelessWidget {
  final double t;
  final Widget child;
  const _Shimmer({required this.t, required this.child});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) {
        final dx = (t * 2 - 0.5) * bounds.width;
        return LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.35, 0.5, 0.65],
        ).createShader(Rect.fromLTWH(dx - bounds.width / 2, 0, bounds.width, bounds.height));
      },
      child: child,
    );
  }
}

Color get _bone => Colors.white.withValues(alpha: 0.07);

class _Bars extends StatelessWidget {
  final double t;
  const _Bars({required this.t});

  @override
  Widget build(BuildContext context) {
    const n = 9;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: FractionallySizedBox(
              heightFactor: 0.3 + 0.6 * (0.5 + 0.5 * math.sin(2 * math.pi * (t + i / n))),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [AppColors.accent.withValues(alpha: 0.10), AppColors.accent.withValues(alpha: 0.35)],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  final double t;
  _WavePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    void wave(double amp, double freq, double phase, Color color) {
      final path = Path();
      for (var x = 0.0; x <= size.width; x += 3) {
        final y = size.height / 2 +
            amp * size.height * 0.38 * math.sin(freq * x / size.width * 2 * math.pi + phase);
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }

    final phase = t * 2 * math.pi;
    wave(1.0, 2, phase, AppColors.accent.withValues(alpha: 0.6));
    wave(0.6, 3, -phase * 1.5, const Color(0xFF4ADE80).withValues(alpha: 0.45));
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.t != t;
}

class _QuizSkeleton extends StatelessWidget {
  const _QuizSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: _bone, borderRadius: BorderRadius.circular(6)),
        );
    Widget option() => Expanded(
          child: Container(
            height: 34,
            decoration: BoxDecoration(
              color: _bone,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        bar(260, 14),
        const SizedBox(height: 8),
        bar(180, 14),
        const Spacer(),
        Row(children: [option(), const SizedBox(width: 10), option()]),
        const SizedBox(height: 10),
        Row(children: [option(), const SizedBox(width: 10), option()]),
      ],
    );
  }
}

class _RowsSkeleton extends StatelessWidget {
  const _RowsSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget row(double widthFactor) => Row(
          children: [
            Container(width: 18, height: 18, decoration: BoxDecoration(color: _bone, shape: BoxShape.circle)),
            const SizedBox(width: 12),
            Expanded(
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: widthFactor,
                child: Container(
                  height: 12,
                  decoration: BoxDecoration(color: _bone, borderRadius: BorderRadius.circular(6)),
                ),
              ),
            ),
          ],
        );
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [row(0.85), row(0.6), row(0.75), row(0.5)],
    );
  }
}
