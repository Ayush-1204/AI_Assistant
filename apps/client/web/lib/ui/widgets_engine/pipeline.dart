import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// System / pipeline diagram: a row of numbered stage cards joined by arrows. The active stage
/// glows, the arrows into and out of it march, the stats panel shows the global numbers plus the
/// active stage's own, and a details panel explains the stage (with an optional payload sample).
///
/// JSON: {title, subtitle?, stats?:[{label, value}],
///        stages:[{title, subtitle?, metric?, detail?, payload?, payload_label?, stats?:[{label, value}]}]}
class PipelineBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const PipelineBlock({super.key, required this.data, this.embedded = false});

  @override
  State<PipelineBlock> createState() => _PipelineBlockState();
}

class _PipelineBlockState extends State<PipelineBlock> with SingleTickerProviderStateMixin {
  int _active = 0;
  // Same 1400 ms loop as the skeleton cards: marching dashes on the active arrows.
  late final AnimationController _march =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  final _scroll = ScrollController();
  final List<GlobalKey> _keys = [];

  List<Map<String, dynamic>> get _stages => asMapList(widget.data['stages'], max: 12);

  @override
  void dispose() {
    _march.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= _stages.length) return;
    setState(() => _active = i);
    // Keep the active card in view on narrow screens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = i < _keys.length ? _keys[i].currentContext : null;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5, duration: AppMotion.medium, curve: AppMotion.curve);
    });
  }

  @override
  Widget build(BuildContext context) {
    final stages = _stages;
    if (stages.isEmpty) return const SizedBox.shrink();
    while (_keys.length < stages.length) {
      _keys.add(GlobalKey());
    }
    final i = _active.clamp(0, stages.length - 1);
    final stage = stages[i];

    // Global stats, with the active stage's stats replacing same-label ones or added after.
    final stats = <String, String>{
      for (final s in asMapList(widget.data['stats'], max: 4)) asText(s['label']): asText(s['value']),
    };
    for (final s in asMapList(stage['stats'], max: 4)) {
      stats[asText(s['label'])] = asText(s['value']);
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stats.isNotEmpty) ...[
          WidgetPanel(
            child: Wrap(
              spacing: AppSpace.xxl,
              runSpacing: AppSpace.md,
              children: [
                for (final e in stats.entries.take(4))
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.key, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                        const SizedBox(height: 4),
                        AnimatedSwitcher(
                          duration: AppMotion.fast,
                          child: Text(e.value,
                              key: ValueKey('${e.key}=${e.value}'),
                              style: const TextStyle(fontSize: 24, color: Colors.white, fontWeight: FontWeight.w300)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        WidgetPanel(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xl, horizontal: AppSpace.md),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var s = 0; s < stages.length; s++) ...[
                  if (s > 0)
                    AnimatedBuilder(
                      animation: _march,
                      builder: (_, __) => CustomPaint(
                        size: const Size(34, 14),
                        painter: _ArrowPainter(active: s == i || s - 1 == i, phase: _march.value),
                      ),
                    ),
                  _StageCard(
                    key: _keys[s],
                    index: s,
                    stage: stages[s],
                    active: s == i,
                    onTap: () => _go(s),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '${i + 1}. ${asText(stage['title'])}${stage['metric'] != null ? ' (${asText(stage['metric'])})' : ''}',
                      style: AppText.body.copyWith(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  _PillButton(label: 'Prev stage', onTap: i > 0 ? () => _go(i - 1) : null),
                  const SizedBox(width: AppSpace.sm),
                  _PillButton(label: 'Next stage', onTap: i < stages.length - 1 ? () => _go(i + 1) : null),
                ],
              ),
              if (stage['detail'] != null) ...[
                const SizedBox(height: AppSpace.sm),
                Text(asText(stage['detail']), style: AppText.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.55)),
              ],
              if (stage['payload'] != null) ...[
                const SizedBox(height: AppSpace.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpace.md),
                  decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.lg)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(asText(stage['payload_label'], 'Sample payload'),
                          style: AppText.caption.copyWith(color: AppColors.textTertiary)),
                      const SizedBox(height: 4),
                      SelectableText(
                        stage['payload'] is String ? stage['payload'] as String : _compactJson(stage['payload']),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: Colors.white, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }

  static String _compactJson(dynamic v) {
    if (v is Map) {
      return '{${v.entries.map((e) => '"${e.key}": ${e.value is String ? '"${e.value}"' : e.value}').join(', ')}}';
    }
    return v.toString();
  }
}

class _StageCard extends StatefulWidget {
  final int index;
  final Map<String, dynamic> stage;
  final bool active;
  final VoidCallback onTap;
  const _StageCard({super.key, required this.index, required this.stage, required this.active, required this.onTap});

  @override
  State<_StageCard> createState() => _StageCardState();
}

class _StageCardState extends State<_StageCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11.5,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w600,
      color: active ? Colors.white.withValues(alpha: 0.8) : AppColors.textTertiary,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          width: 128,
          height: 104, // equal heights even when a title wraps
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: AppSpace.md),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF1E2F7A) : AppColors.surfaceRaised,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: active ? const Color(0xFF9DB4FF) : Colors.white.withValues(alpha: _hover ? 0.22 : 0.10),
              width: active ? 1.6 : 1,
            ),
            boxShadow: active
                ? [BoxShadow(color: const Color(0xFF5B7CFF).withValues(alpha: 0.35), blurRadius: 18)]
                : const [],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('STAGE ${(widget.index + 1).toString().padLeft(2, '0')}', style: mono),
              const SizedBox(height: 6),
              Text(
                asText(widget.stage['title']),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: active ? Colors.white : AppColors.textPrimary),
              ),
              if (widget.stage['subtitle'] != null || widget.stage['metric'] != null) ...[
                const SizedBox(height: 4),
                Text(
                  asText(widget.stage['subtitle'] ?? widget.stage['metric']),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: active ? Colors.white70 : AppColors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  final bool active;
  final double phase;
  _ArrowPainter({required this.active, required this.phase});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final color = active ? const Color(0xFF9DB4FF) : Colors.white.withValues(alpha: 0.35);
    final paint = Paint()
      ..color = color
      ..strokeWidth = active ? 1.8 : 1.3
      ..strokeCap = StrokeCap.round;
    final end = size.width - 4;
    if (active) {
      // Marching dashes toward the arrow head.
      for (double x = -8 + phase * 8; x < end - 4; x += 8) {
        final a = math.max(2.0, x), b = math.min(end - 4, x + 4);
        if (b > a) canvas.drawLine(Offset(a, y), Offset(b, y), paint);
      }
    } else {
      canvas.drawLine(Offset(2, y), Offset(end - 4, y), paint);
    }
    final head = Path()
      ..moveTo(end, y)
      ..lineTo(end - 6, y - 4)
      ..lineTo(end - 6, y + 4)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.active != active || old.phase != phase;
}

class _PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _PillButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: AppColors.borderStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      child: Text(label),
    );
  }
}
