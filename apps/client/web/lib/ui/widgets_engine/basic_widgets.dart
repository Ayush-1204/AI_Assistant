import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../markdown/ai_message_renderer.dart';
import 'widget_tokens.dart';
import 'widget_frame.dart';
import 'widget_registry.dart';
import 'widget_scope.dart';
import 'step_slides.dart';

// ───────────────────────────── Checklist ─────────────────────────────

/// Tick-box list. Ticks are saved back into the stored message (so they survive reloads
/// and the assistant sees them in later turns).
class ChecklistBlock extends ConsumerStatefulWidget {
  final Map<String, dynamic> data;
  const ChecklistBlock({super.key, required this.data});

  @override
  ConsumerState<ChecklistBlock> createState() => _ChecklistBlockState();
}

class _ChecklistBlockState extends ConsumerState<ChecklistBlock> {
  late List<Map<String, dynamic>> _items;
  Timer? _saveDebounce;
  Set<String> _lastSaved = {};

  @override
  void initState() {
    super.initState();
    _items = asMapList(widget.data['items'], max: 50);
    for (var i = 0; i < _items.length; i++) {
      _items[i]['id'] ??= 'item-${i + 1}';
    }
    _lastSaved = _checkedIds();
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    super.dispose();
  }

  Set<String> _checkedIds() =>
      _items.where((i) => i['checked'] == true).map((i) => i['id'].toString()).toSet();

  void _toggle(int i) {
    setState(() => _items[i]['checked'] = !(_items[i]['checked'] == true));
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), _save);
  }

  Future<void> _save() async {
    final scope = WidgetBlockScope.maybeOf(context);
    final widgetId = widget.data['id']?.toString();
    if (scope?.conversationId == null || scope?.messageIndex == null || widgetId == null) return;
    final checked = _checkedIds();
    try {
      await ref.read(apiClientProvider).updateWidgetState(
            scope!.conversationId!, scope.messageIndex!, widgetId, checked.toList());
      _lastSaved = checked;
    } catch (e) {
      if (!mounted) return;
      // Revert to what the server has, and say so
      setState(() {
        for (final item in _items) {
          item['checked'] = _lastSaved.contains(item['id'].toString());
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Couldn\'t save checklist: ${e.toString().replaceFirst('Exception: ', '')}'),
        behavior: SnackBarBehavior.floating,
        width: 420,
        backgroundColor: AppColors.danger.withValues(alpha: 0.9),
      ));
    }
  }

  void _reset() {
    setState(() {
      for (final item in _items) {
        item['checked'] = false;
      }
    });
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 300), _save);
  }

  @override
  Widget build(BuildContext context) {
    final done = _items.where((i) => i['checked'] == true).length;
    return WidgetFrame(
      title: asText(widget.data['title'], 'Checklist'),
      subtitle: _items.isEmpty ? null : '$done of ${_items.length} done',
      trailing: Tooltip(
        message: 'Uncheck all',
        child: IconButton(
          icon: Icon(Icons.restart_alt, size: 18, color: AppColors.textSecondary),
          onPressed: done == 0 ? null : _reset,
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: () => _toggle(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: AppMotion.fast,
                      curve: AppMotion.curve,
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.only(top: 1),
                      decoration: BoxDecoration(
                        color: _items[i]['checked'] == true ? AppColors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _items[i]['checked'] == true ? AppColors.accent : Colors.white.withValues(alpha: 0.5),
                          width: 1.5,
                        ),
                      ),
                      child: _items[i]['checked'] == true
                          ? const Icon(Icons.check, size: 14, color: Colors.black)
                          : null,
                    ),
                    const SizedBox(width: AppSpace.md),
                    Expanded(
                      child: AnimatedDefaultTextStyle(
                        duration: AppMotion.fast,
                        style: AppText.body.copyWith(
                          color: _items[i]['checked'] == true ? AppColors.textTertiary : AppColors.textPrimary,
                          decoration: _items[i]['checked'] == true ? TextDecoration.lineThrough : TextDecoration.none,
                          decorationColor: AppColors.textTertiary,
                        ),
                        child: Text(asText(_items[i]['text'])),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Steps ─────────────────────────────

/// Numbered procedure with a dotted rail between steps and optional tip/warning notes.
/// Steps with pictures (`image` URL or `image_query`) or `"layout": "slides"` are shown as a
/// one-step-at-a-time presentation instead (see step_slides.dart); [forceList] shows the list.
class StepsBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool forceList;
  const StepsBlock({super.key, required this.data, this.forceList = false});

  @override
  Widget build(BuildContext context) {
    final steps = asMapList(data['steps'], max: 30);
    final hasImages = steps.any((s) => s['image'] != null || s['image_query'] != null);
    if (!forceList && (hasImages || asText(data['layout']) == 'slides')) {
      return StepSlidesBlock(data: data);
    }
    final title = data['title'];
    final requirements = parseRequirements(data['requirements']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(asText(title), style: AppText.sectionTitle),
            const SizedBox(height: AppSpace.lg),
          ],
          // Things you make: ingredients / materials / tools come before the steps.
          if (requirements.isNotEmpty) ...[
            Text("What you'll need", style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: AppSpace.xs),
            RequirementsList(groups: requirements),
            const SizedBox(height: AppSpace.xl),
          ],
          for (var i = 0; i < steps.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 28,
                    child: Column(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
                          ),
                          child: Text('${i + 1}', style: AppText.caption.copyWith(fontWeight: FontWeight.w600)),
                        ),
                        if (i < steps.length - 1)
                          Expanded(child: CustomPaint(painter: _DottedRailPainter(), size: const Size(2, double.infinity))),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.lg),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: i < steps.length - 1 ? AppSpace.xl : 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(asText(steps[i]['title']), style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                          if (steps[i]['image'] != null || steps[i]['image_query'] != null) ...[
                            const SizedBox(height: AppSpace.sm),
                            SizedBox(
                              height: 160,
                              width: 280,
                              child: StepImage(url: steps[i]['image']?.toString(), query: steps[i]['image_query']?.toString()),
                            ),
                          ],
                          if (steps[i]['body'] != null) ...[
                            const SizedBox(height: AppSpace.sm),
                            AiMessageRenderer(text: asText(steps[i]['body']), wrapInSelectionArea: false),
                          ],
                          if (steps[i]['note'] != null) StepNote(text: asText(steps[i]['note']), kind: asText(steps[i]['note_kind'], 'tip')),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class StepNote extends StatelessWidget {
  final String text;
  final String kind;
  const StepNote({super.key, required this.text, required this.kind});

  @override
  Widget build(BuildContext context) {
    final warn = kind == 'warning' || kind == 'danger';
    final color = warn ? AppColors.warning : AppColors.accent;
    return Container(
      margin: const EdgeInsets.only(top: AppSpace.xs),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(warn ? Icons.warning_amber_rounded : Icons.lightbulb_outline, size: 16, color: color),
          const SizedBox(width: AppSpace.sm),
          Expanded(child: Text(text, style: AppText.bodySmall)),
        ],
      ),
    );
  }
}

class _DottedRailPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5;
    final x = size.width / 2;
    for (double y = 6; y < size.height - 4; y += 6) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ───────────────────────────── Timeline ─────────────────────────────

/// Chronological events: hollow markers on a dotted rail, title, italic date, body.
class TimelineBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  const TimelineBlock({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final events = asMapList(data['events'], max: 40);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (data['title'] != null) ...[
            Text(asText(data['title']), style: AppText.sectionTitle),
            const SizedBox(height: AppSpace.lg),
          ],
          for (var i = 0; i < events.length; i++)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 22,
                    child: Column(
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          margin: const EdgeInsets.only(top: 2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1.3),
                          ),
                        ),
                        if (i < events.length - 1)
                          Expanded(child: CustomPaint(painter: _DottedRailPainter(), size: const Size(2, double.infinity))),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.lg),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: i < events.length - 1 ? AppSpace.xl : 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(asText(events[i]['title']), style: AppText.body.copyWith(fontWeight: FontWeight.w600)),
                          if (events[i]['date'] != null) ...[
                            const SizedBox(height: 2),
                            Text(asText(events[i]['date']),
                                style: AppText.caption.copyWith(color: AppColors.textSecondary, fontStyle: FontStyle.italic)),
                          ],
                          if (events[i]['body'] != null) ...[
                            const SizedBox(height: AppSpace.sm),
                            Text(asText(events[i]['body']), style: AppText.body.copyWith(color: Colors.white.withValues(alpha: 0.85))),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Stats ─────────────────────────────

/// Row of metric tiles (wraps on narrow widths) with an optional ▲/▼ delta.
class StatsBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  /// When embedded in another widget (e.g. above a chart) skip the outer frame.
  final bool embedded;
  const StatsBlock({super.key, required this.data, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final items = asMapList(data['items'], max: 8);
    final tiles = LayoutBuilder(builder: (context, c) {
      final perRow = c.maxWidth > 640 ? items.length.clamp(1, 4) : (c.maxWidth > 360 ? 2 : 1);
      final width = (c.maxWidth - (perRow - 1) * AppSpace.md) / perRow;
      return Wrap(
        spacing: AppSpace.md,
        runSpacing: AppSpace.md,
        children: [
          for (final it in items)
            SizedBox(
              width: width,
              child: WidgetPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(asText(it['label']), style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                    const SizedBox(height: AppSpace.xs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(asText(it['value']),
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w400, color: Colors.white, letterSpacing: -0.5)),
                    ),
                    if (it['delta'] != null) ...[
                      const SizedBox(height: 2),
                      _Delta(text: asText(it['delta'])),
                    ],
                    if (it['hint'] != null) ...[
                      const SizedBox(height: 2),
                      Text(asText(it['hint']), style: AppText.caption.copyWith(color: AppColors.textTertiary)),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    });
    if (embedded) return tiles;
    return WidgetFrame(title: data['title']?.toString(), subtitle: data['subtitle']?.toString(), child: tiles);
  }
}

class _Delta extends StatelessWidget {
  final String text;
  const _Delta({required this.text});

  @override
  Widget build(BuildContext context) {
    final down = text.trim().startsWith('-');
    final color = down ? AppColors.danger : AppColors.success;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(down ? Icons.arrow_drop_down : Icons.arrow_drop_up, size: 18, color: color),
        Text(text.replaceFirst(RegExp(r'^[+-]'), ''), style: AppText.caption.copyWith(color: color, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

// ───────────────────────────── Quiz ─────────────────────────────

/// Multiple-choice quiz: one question at a time, instant right/wrong colouring,
/// explanation, running score and a results screen with retry.
class QuizBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const QuizBlock({super.key, required this.data, this.embedded = false});

  @override
  State<QuizBlock> createState() => _QuizBlockState();
}

class _QuizBlockState extends State<QuizBlock> {
  late final List<Map<String, dynamic>> _questions = asMapList(widget.data['questions'], max: 20);
  int _index = 0;
  int _score = 0;
  int? _picked;
  bool _finished = false;

  int _answerOf(Map<String, dynamic> q) {
    final a = q['answer'];
    if (a is num) return a.toInt();
    final options = (q['options'] as List?)?.map((e) => e.toString()).toList() ?? const [];
    final asLetter = a is String && a.length == 1 ? 'ABCDEFGH'.indexOf(a.toUpperCase()) : -1;
    if (asLetter >= 0) return asLetter;
    return options.indexOf(asText(a));
  }

  void _pick(int i) {
    if (_picked != null) return;
    setState(() {
      _picked = i;
      if (i == _answerOf(_questions[_index])) _score++;
    });
  }

  void _next() {
    setState(() {
      if (_index < _questions.length - 1) {
        _index++;
        _picked = null;
      } else {
        _finished = true;
      }
    });
  }

  void _restart() => setState(() {
        _index = 0;
        _score = 0;
        _picked = null;
        _finished = false;
      });

  @override
  Widget build(BuildContext context) {
    if (_questions.isEmpty) return const SizedBox.shrink();
    final body = _finished ? _results() : _question();
    if (widget.embedded) return body;
    return WidgetFrame(
      title: asText(widget.data['title'], 'Quiz'),
      subtitle: widget.data['subtitle']?.toString(),
      child: body,
    );
  }

  Widget _results() {
    final pct = (_score / _questions.length * 100).round();
    return Column(
      children: [
        const SizedBox(height: AppSpace.lg),
        Text('$_score / ${_questions.length}', style: const TextStyle(fontSize: 44, color: Colors.white, fontWeight: FontWeight.w300)),
        const SizedBox(height: AppSpace.xs),
        Text(pct >= 80 ? 'Excellent work!' : pct >= 50 ? 'Good effort, review the misses.' : 'Keep practising, you\'ll get there.',
            style: AppText.body.copyWith(color: AppColors.textSecondary)),
        const SizedBox(height: AppSpace.lg),
        OutlinedButton.icon(
          onPressed: _restart,
          icon: const Icon(Icons.replay, size: 16),
          label: const Text('Try again'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(color: AppColors.borderStrong),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          ),
        ),
      ],
    );
  }

  Widget _question() {
    final q = _questions[_index];
    final options = (q['options'] as List?)?.map((e) => e.toString()).take(8).toList() ?? const <String>[];
    final answer = _answerOf(q);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Question ${_index + 1} of ${_questions.length}', style: AppText.bodySmall.copyWith(color: AppColors.textSecondary)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.pill)),
              child: Text('Score: $_score / ${_questions.length}',
                  style: AppText.caption.copyWith(fontFamily: 'monospace')),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          child: Text('${_index + 1}. ${asText(q['q'] ?? q['question'])}',
              style: AppText.sectionTitle.copyWith(fontWeight: FontWeight.w500)),
        ),
        const SizedBox(height: AppSpace.md),
        LayoutBuilder(builder: (context, c) {
          final twoCols = c.maxWidth > 520;
          final w = twoCols ? (c.maxWidth - AppSpace.md) / 2 : c.maxWidth;
          return Wrap(
            spacing: AppSpace.md,
            runSpacing: AppSpace.md,
            children: [
              for (var i = 0; i < options.length; i++)
                SizedBox(width: w, child: _option(i, options[i], answer)),
            ],
          );
        }),
        if (_picked != null) ...[
          const SizedBox(height: AppSpace.md),
          if (q['explanation'] != null)
            Text(asText(q['explanation']), style: AppText.bodySmall.copyWith(color: Colors.white.withValues(alpha: 0.8))),
          const SizedBox(height: AppSpace.md),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _next,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
              ),
              child: Text(_index < _questions.length - 1 ? 'Next question' : 'See results'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _option(int i, String text, int answer) {
    final revealed = _picked != null;
    final isAnswer = i == answer;
    final isPicked = i == _picked;
    Color border = AppColors.borderStrong;
    Color bg = Colors.transparent;
    IconData? icon;
    if (revealed && isAnswer) {
      border = AppColors.success;
      bg = AppColors.success.withValues(alpha: 0.12);
      icon = Icons.check_circle;
    } else if (revealed && isPicked) {
      border = AppColors.danger;
      bg = AppColors.danger.withValues(alpha: 0.12);
      icon = Icons.cancel;
    }
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      onTap: revealed ? null : () => _pick(i),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.curve,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Expanded(child: Text(text, style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w500))),
            if (icon != null) Icon(icon, size: 18, color: border),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────── Tabs ─────────────────────────────

/// Segmented tabs, each holding another widget (graph, quiz, stats …).
class TabsBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  const TabsBlock({super.key, required this.data});

  @override
  State<TabsBlock> createState() => _TabsBlockState();
}

class _TabsBlockState extends State<TabsBlock> {
  int _active = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = asMapList(widget.data['tabs'], max: 6);
    if (tabs.isEmpty) return const SizedBox.shrink();
    final current = tabs[_active.clamp(0, tabs.length - 1)];
    final inner = current['widget'] is Map ? Map<String, dynamic>.from(current['widget'] as Map) : <String, dynamic>{};
    return WidgetFrame(
      title: widget.data['title']?.toString(),
      subtitle: widget.data['subtitle']?.toString(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.xl)),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < tabs.length; i++)
                  InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    onTap: () => setState(() => _active = i),
                    child: AnimatedContainer(
                      duration: AppMotion.fast,
                      curve: AppMotion.curve,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 10),
                      decoration: BoxDecoration(
                        color: i == _active ? AppColors.surfaceRaised : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(color: i == _active ? AppColors.borderStrong : Colors.transparent),
                      ),
                      child: Text(asText(tabs[i]['label'], 'Tab ${i + 1}'),
                          style: AppText.bodySmall.copyWith(
                              color: i == _active ? AppColors.textPrimary : AppColors.textSecondary,
                              fontWeight: i == _active ? FontWeight.w600 : FontWeight.w500)),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          KeyedSubtree(
            key: ValueKey('tab-$_active'),
            child: buildInteractiveWidget(asText(inner['type']), inner, embedded: true) ??
                Text('Unsupported tab content', style: AppText.caption.copyWith(color: AppColors.textTertiary)),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────────── Suggestions ─────────────────────────────

/// "Want to try…?" follow-up cards; tapping one sends its prompt.
class SuggestionsBlock extends StatelessWidget {
  final Map<String, dynamic> data;
  const SuggestionsBlock({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final items = asMapList(data['items'], max: 4);
    final scope = WidgetBlockScope.maybeOf(context);
    final enabled = scope?.onPrompt != null && !(scope?.isStreaming ?? false);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(asText(data['title'], 'Want to explore further?'), style: AppText.sectionTitle),
          const SizedBox(height: AppSpace.md),
          LayoutBuilder(builder: (context, c) {
            final perRow = c.maxWidth > 640 ? 3 : (c.maxWidth > 400 ? 2 : 1);
            final w = (c.maxWidth - (perRow - 1) * AppSpace.md) / perRow;
            return Wrap(
              spacing: AppSpace.md,
              runSpacing: AppSpace.md,
              children: [
                for (final it in items)
                  SizedBox(
                    width: w,
                    child: Tooltip(
                      message: 'Ask: ${asText(it['prompt'] ?? it['label'])}',
                      waitDuration: const Duration(milliseconds: 500),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.xl),
                        onTap: enabled ? () => scope!.onPrompt!(asText(it['prompt'] ?? it['label'])) : null,
                        child: Container(
                          height: 120,
                          padding: const EdgeInsets.all(AppSpace.lg),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceRaised,
                            borderRadius: BorderRadius.circular(AppRadius.xl),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(asText(it['label']),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w500)),
                              ),
                              Icon(Icons.subdirectory_arrow_right, size: 16, color: AppColors.textSecondary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }
}
