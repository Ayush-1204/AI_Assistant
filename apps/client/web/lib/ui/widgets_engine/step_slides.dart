import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/hover_zoom_image.dart';
import '../markdown/ai_message_renderer.dart';
import 'basic_widgets.dart';
import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Step-by-step guide as a sequential presentation: one step per slide with its own picture,
/// a progress bar, Prev/Next and a toggle to the full list. Used for recipes and how-tos.
///
/// Each step may carry `image` (a URL) or `image_query` (a short description; the picture is
/// looked up through /media/image-search and loaded via /media/proxy).
class StepSlidesBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  const StepSlidesBlock({super.key, required this.data});

  @override
  State<StepSlidesBlock> createState() => _StepSlidesBlockState();
}

class _StepSlidesBlockState extends State<StepSlidesBlock> {
  int _index = 0;
  bool _list = false;
  // Requirements ticked off while gathering; kept across slide changes.
  final Set<String> _gathered = {};
  // Same paging as the Workspace news card: PageView, 300 ms Curves.ease, swipeable.
  PageController _pageController = PageController();
  // Natural height of each slide, so the page area fits the current one.
  final Map<int, double> _heights = {};

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _toggleList() {
    setState(() {
      _list = !_list;
      if (!_list) {
        // Coming back from the list: reopen on the slide we left.
        _pageController.dispose();
        _pageController = PageController(initialPage: _index);
      }
    });
  }

  List<Map<String, dynamic>> get _steps => asMapList(widget.data['steps'], max: 30);

  /// "What you'll need" comes first as its own slide when the guide lists requirements.
  List<Map<String, dynamic>> get _pages {
    final reqs = parseRequirements(widget.data['requirements']);
    return [
      if (reqs.isNotEmpty)
        {
          '_requirements': reqs,
          if (widget.data['requirements_image_query'] != null) 'image_query': widget.data['requirements_image_query'],
        },
      ..._steps,
    ];
  }

  void _go(int i) {
    final n = _pages.length;
    if (i < 0 || i >= n || i == _index || !_pageController.hasClients) return;
    if (i == _index + 1) {
      _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.ease);
    } else if (i == _index - 1) {
      _pageController.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.ease);
    } else {
      _pageController.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.ease);
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = _pages;
    if (steps.isEmpty) return const SizedBox.shrink();
    final i = _index.clamp(0, steps.length - 1);
    final step = steps[i];
    final last = i == steps.length - 1;
    final reqOffset = steps.first.containsKey('_requirements') ? 1 : 0;
    final stepCount = steps.length - reqOffset;
    final onRequirements = step.containsKey('_requirements');

    final toggle = IconButton(
      tooltip: _list ? 'Show as slides' : 'Show all steps',
      onPressed: _toggleList,
      icon: Icon(_list ? Icons.view_carousel_outlined : Icons.format_list_numbered_rounded, color: AppColors.textSecondary, size: 20),
    );

    if (_list) {
      return WidgetFrame(
        title: widget.data['title']?.toString(),
        subtitle: '$stepCount steps',
        trailing: toggle,
        child: StepsBlock(data: {...widget.data, 'title': null}, forceList: true),
      );
    }

    return WidgetFrame(
      title: widget.data['title']?.toString(),
      subtitle: widget.data['subtitle']?.toString() ?? '$stepCount steps',
      trailing: toggle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Progress: one segment per step, tappable.
          Row(
            children: [
              for (var s = 0; s < steps.length; s++)
                Expanded(
                  child: GestureDetector(
                    onTap: () => _go(s),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Padding(
                        padding: EdgeInsets.only(right: s == steps.length - 1 ? 0 : 4),
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          curve: AppMotion.curve,
                          height: 4,
                          decoration: BoxDecoration(
                            color: s <= i ? AppColors.accent : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          // Page area follows the current slide's height (same 300 ms ease as the page turn).
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.ease,
            height: _heights[i] ?? 520,
            child: PageView.builder(
              physics: const PageScrollPhysics(parent: ClampingScrollPhysics()),
              controller: _pageController,
              itemCount: steps.length,
              onPageChanged: (p) => setState(() => _index = p),
              itemBuilder: (context, p) {
                final page = steps[p];
                final slide = page.containsKey('_requirements')
                    ? _RequirementsSlide(
                        groups: page['_requirements'] as List<RequirementGroup>,
                        imageQuery: page['image_query']?.toString(),
                        gathered: _gathered,
                      )
                    : _Slide(step: page, number: p - reqOffset + 1, total: stepCount);
                // Let the slide take its natural height, measure it, and size the PageView to it.
                return OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: _MeasureHeight(
                    onChange: (h) {
                      if (_heights[p] != h) setState(() => _heights[p] = h);
                    },
                    child: Padding(padding: const EdgeInsets.only(right: 1), child: slide),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: i == 0 ? null : () => _go(i - 1),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Previous'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: AppColors.borderStrong),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
              ),
              const Spacer(),
              Text(onRequirements ? 'Before you start' : '${i - reqOffset + 1} / $stepCount',
                  style: AppText.caption.copyWith(color: AppColors.textTertiary)),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => last ? _go(0) : _go(i + 1),
                icon: Icon(last ? Icons.replay_rounded : Icons.chevron_right_rounded, size: 18),
                label: Text(last ? 'Start over' : (onRequirements ? "Got everything — start" : 'Next step')),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                ),
              ),
            ],
          ),
          // Keep the other steps' pictures loading in the background so slides switch instantly.
          Offstage(
            child: Row(children: [
              for (var s = 0; s < steps.length; s++)
                if (s != i)
                  SizedBox(
                    width: 1,
                    height: 1,
                    child: StepImage(url: steps[s]['image']?.toString(), query: steps[s]['image_query']?.toString()),
                  ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// Reports its child's laid-out height (used to fit the PageView to the current slide).
class _MeasureHeight extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onChange;
  const _MeasureHeight({required this.onChange, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureHeight(onChange);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureHeight renderObject) => renderObject.onChange = onChange;
}

class _RenderMeasureHeight extends RenderProxyBox {
  ValueChanged<double> onChange;
  double? _last;
  _RenderMeasureHeight(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h != _last) {
      _last = h;
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange(h));
    }
  }
}

// ───────────────────────── Requirements ("What you'll need") ─────────────────────────

class RequirementItem {
  final String name;
  final String? amount;
  final String? imageQuery;
  final String? image;
  const RequirementItem(this.name, {this.amount, this.imageQuery, this.image});
  bool get hasImage => imageQuery != null || image != null;
  String get key => '${amount ?? ''}|$name';
}

class RequirementGroup {
  final String? title;
  final List<RequirementItem> items;
  const RequirementGroup(this.title, this.items);
}

/// Accepts the shapes the model may send for `requirements`:
/// ["500 g flour", …] · [{"item","amount"?,"image_query"?}, …] · [{"group","items":[…]}, …].
List<RequirementGroup> parseRequirements(dynamic v) {
  if (v is! List || v.isEmpty) return const [];
  RequirementItem? item(dynamic e) {
    if (e is String) return e.trim().isEmpty ? null : RequirementItem(e.trim());
    if (e is Map) {
      final name = asText(e['item'] ?? e['name'] ?? e['label']).trim();
      if (name.isEmpty) return null;
      final amount = asText(e['amount'] ?? e['qty'] ?? e['quantity']).trim();
      // "–", "-", "n/a" mean "no amount" (tools, pinches) — don't show them.
      final noAmount = amount.isEmpty || const {'–', '-', '—', 'n/a', 'na', 'none'}.contains(amount.toLowerCase());
      return RequirementItem(
        name,
        amount: noAmount ? null : amount,
        imageQuery: e['image_query']?.toString(),
        image: e['image']?.toString(),
      );
    }
    return null;
  }

  final groups = <RequirementGroup>[];
  final loose = <RequirementItem>[];
  for (final e in v.take(40)) {
    if (e is Map && e['items'] is List) {
      final items = (e['items'] as List).map(item).whereType<RequirementItem>().toList();
      if (items.isNotEmpty) groups.add(RequirementGroup(asText(e['group'] ?? e['title'] ?? e['label']).trim().isEmpty ? null : asText(e['group'] ?? e['title'] ?? e['label']), items));
    } else {
      final it = item(e);
      if (it != null) loose.add(it);
    }
  }
  return [if (loose.isNotEmpty) RequirementGroup(null, loose), ...groups];
}

/// Tick-off list of ingredients / materials / tools. Items with pictures show as photo cards.
class RequirementsList extends StatefulWidget {
  final List<RequirementGroup> groups;
  final Set<String>? gathered; // shared with the slides so ticks survive slide changes
  const RequirementsList({super.key, required this.groups, this.gathered});

  @override
  State<RequirementsList> createState() => _RequirementsListState();
}

class _RequirementsListState extends State<RequirementsList> {
  late final Set<String> _gathered = widget.gathered ?? <String>{};

  void _toggle(RequirementItem it) => setState(() => _gathered.contains(it.key) ? _gathered.remove(it.key) : _gathered.add(it.key));

  @override
  Widget build(BuildContext context) {
    final total = widget.groups.fold<int>(0, (n, g) => n + g.items.length);
    final done = widget.groups.expand((g) => g.items).where((it) => _gathered.contains(it.key)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$done of $total ready', style: AppText.caption.copyWith(color: AppColors.textTertiary)),
        for (final g in widget.groups) ...[
          const SizedBox(height: AppSpace.md),
          if (g.title != null) ...[
            Text(g.title!.toUpperCase(), style: AppText.overline.copyWith(color: AppColors.textTertiary)),
            const SizedBox(height: AppSpace.sm),
          ],
          if (g.items.any((it) => it.hasImage))
            Wrap(
              spacing: AppSpace.md,
              runSpacing: AppSpace.md,
              children: [for (final it in g.items) _ItemCard(item: it, done: _gathered.contains(it.key), onTap: () => _toggle(it))],
            )
          else
            for (final it in g.items) _ItemRow(item: it, done: _gathered.contains(it.key), onTap: () => _toggle(it)),
        ],
      ],
    );
  }
}

class _Tick extends StatelessWidget {
  final bool done;
  const _Tick({required this.done});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: AppMotion.fast,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? AppColors.accent : Colors.transparent,
        border: Border.all(color: done ? AppColors.accent : Colors.white.withValues(alpha: 0.45), width: 1.4),
      ),
      child: done ? const Icon(Icons.check_rounded, size: 14, color: Colors.white) : null,
    );
  }
}

class _ItemRow extends StatelessWidget {
  final RequirementItem item;
  final bool done;
  final VoidCallback onTap;
  const _ItemRow({required this.item, required this.done, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            _Tick(done: done),
            const SizedBox(width: AppSpace.md),
            if (item.amount != null) ...[
              Text(item.amount!, style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(item.name,
                  style: AppText.bodySmall.copyWith(
                    color: done ? AppColors.textTertiary : AppColors.textPrimary,
                    decoration: done ? TextDecoration.lineThrough : null,
                  )),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final RequirementItem item;
  final bool done;
  final VoidCallback onTap;
  const _ItemCard({required this.item, required this.done, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                SizedBox(
                  height: 96,
                  width: 132,
                  child: item.hasImage ? StepImage(url: item.image, query: item.imageQuery) : Container(color: AppColors.surface),
                ),
                // Dark backing so the tick stays visible on bright photos.
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                    child: _Tick(done: done),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                  color: done ? AppColors.textTertiary : AppColors.textPrimary,
                  decoration: done ? TextDecoration.lineThrough : null,
                )),
            if (item.amount != null) Text(item.amount!, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _RequirementsSlide extends StatelessWidget {
  final List<RequirementGroup> groups;
  final String? imageQuery;
  final Set<String> gathered;
  const _RequirementsSlide({required this.groups, required this.imageQuery, required this.gathered});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (imageQuery != null) ...[
          SizedBox(height: 240, width: double.infinity, child: StepImage(query: imageQuery)),
          const SizedBox(height: AppSpace.lg),
        ],
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
              child: const Icon(Icons.inventory_2_outlined, size: 15, color: Colors.white),
            ),
            const SizedBox(width: AppSpace.md),
            Text('BEFORE YOU START', style: AppText.overline.copyWith(color: AppColors.textTertiary)),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Text("What you'll need", style: AppText.body.copyWith(fontSize: 18, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpace.xs),
        RequirementsList(groups: groups, gathered: gathered),
      ],
    );
  }
}

class _Slide extends StatelessWidget {
  final Map<String, dynamic> step;
  final int number, total;
  const _Slide({required this.step, required this.number, required this.total});

  @override
  Widget build(BuildContext context) {
    final hasImage = step['image'] != null || step['image_query'] != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasImage) ...[
          SizedBox(
            height: 300,
            width: double.infinity,
            child: StepImage(url: step['image']?.toString(), query: step['image_query']?.toString()),
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
              child: Text('$number', style: AppText.caption.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: AppSpace.md),
            Text('STEP $number OF $total', style: AppText.overline.copyWith(color: AppColors.textTertiary)),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Text(asText(step['title']), style: AppText.body.copyWith(fontSize: 18, fontWeight: FontWeight.w600)),
        if (step['body'] != null) ...[
          const SizedBox(height: AppSpace.sm),
          AiMessageRenderer(text: asText(step['body']), wrapInSelectionArea: false),
        ],
        if (step['note'] != null) StepNote(text: asText(step['note']), kind: asText(step['note_kind'], 'tip')),
      ],
    );
  }
}

/// A step picture from a URL or an image search query, shown through the media proxy.
/// Lookups are cached per query for the whole session.
class StepImage extends ConsumerStatefulWidget {
  final String? url;
  final String? query;
  const StepImage({super.key, this.url, this.query});

  static final Map<String, Future<List<String>>> _lookups = {};

  @override
  ConsumerState<StepImage> createState() => _StepImageState();
}

class _StepImageState extends ConsumerState<StepImage> {
  late Future<List<String>> _src;
  // Index of the candidate being shown; moves on when an image host refuses to serve it.
  int _candidate = 0;

  @override
  void initState() {
    super.initState();
    _src = _resolve();
  }

  Future<List<String>> _resolve() {
    final url = widget.url;
    if (url != null && url.startsWith('http')) return Future.value([url]);
    final q = widget.query?.trim() ?? '';
    if (q.isEmpty) return Future.value(const []);
    final api = ref.read(apiClientProvider);
    return StepImage._lookups.putIfAbsent(q.toLowerCase(), () => api.searchImages(q, count: 3));
  }

  void _tryNext(int failed) {
    if (failed != _candidate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _candidate = failed + 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.xl),
      child: Container(
        color: AppColors.surface,
        child: FutureBuilder<List<String>>(
          future: _src,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const _ImageLoading();
            final urls = snap.data ?? const [];
            if (_candidate >= urls.length) return const _ImageMissing();
            final index = _candidate;
            // Same hover zoom (and two-finger peek) as every other image in the app.
            return HoverZoomImage(
              child: Image.network(
                '${ApiClient.baseUrl}/media/proxy?url=${Uri.encodeComponent(urls[index])}',
                key: ValueKey(urls[index]),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                loadingBuilder: (context, child, progress) => progress == null ? child : const _ImageLoading(),
                errorBuilder: (_, __, ___) {
                  _tryNext(index);
                  return const _ImageLoading();
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ImageLoading extends StatelessWidget {
  const _ImageLoading();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textTertiary),
      ),
    );
  }
}

class _ImageMissing extends StatelessWidget {
  const _ImageMissing();

  @override
  Widget build(BuildContext context) {
    return Center(child: Icon(Icons.image_outlined, color: AppColors.textTertiary, size: 32));
  }
}
