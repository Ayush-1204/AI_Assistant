import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../markdown/ai_message_renderer.dart';
import 'models.dart';
import 'weather_widget.dart' show WeatherCardWidget;
import 'fullscreen_gallery.dart';
import 'registry.dart';
import '../../providers/auth_provider.dart';
import '../../api_client.dart';

import 'package:flutter/services.dart';
import 'package:flutter_highlighter/themes/atom-one-dark.dart';
import '../markdown/builders/selectable_highlight_view.dart';

void _openFullScreenGallery(
    BuildContext context, List<Map<String, String>> images, int initialIndex) {
  Navigator.of(context).push(PageRouteBuilder(
    pageBuilder: (context, animation, secondaryAnimation) =>
        FullScreenGallery(images: images, initialIndex: initialIndex),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  ));
}

class UnknownNodeWidget extends StatelessWidget {
  final UnknownNode node;
  const UnknownNodeWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      color: Colors.red.withValues(alpha: 0.1),
      child: Text('Unknown Component: ${node.rawJson['type']}'),
    );
  }
}

class HoverZoomWrapper extends StatefulWidget {
  final Widget child;
  const HoverZoomWrapper({super.key, required this.child});

  @override
  State<HoverZoomWrapper> createState() => _HoverZoomWrapperState();
}

class _HoverZoomWrapperState extends State<HoverZoomWrapper> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 5000),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class HeadingWidget extends StatelessWidget {
  final HeadingNode node;
  const HeadingWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: AiMessageRenderer(
        text: '${'#' * node.level} ${node.text}',
        wrapInSelectionArea: false,
      ),
    );
  }
}

class ParagraphWidget extends StatelessWidget {
  final ParagraphNode node;
  const ParagraphWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 0.0),
      child: AiMessageRenderer(
        text: _repairWidgetFences(node.text),
        wrapInSelectionArea: false,
      ),
    );
  }
}

/// A ```widget:<type> block squeezed onto one line (or into `inline code`) inside a Paragraph's JSON
/// string renders as code; put it back on its own lines so it becomes the interactive widget.
String _repairWidgetFences(String text) {
  return text.replaceAllMapped(
    RegExp(r'`{1,3}(widget:[a-z_]+)\s*(\{[\s\S]*?\})\s*`{1,3}'),
    (m) => '\n\n```${m.group(1)}\n${m.group(2)}\n```\n\n',
  );
}

class BulletListWidget extends StatelessWidget {
  final BulletListNode node;
  const BulletListWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    final listMarkdown = node.items.map((item) => '* $item').join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 0.0),
      child: AiMessageRenderer(
        text: listMarkdown,
        wrapInSelectionArea: false,
      ),
    );
  }
}

class NumberedListWidget extends StatelessWidget {
  final NumberedListNode node;
  const NumberedListWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    int index = 1;
    final listMarkdown =
        node.items.map((item) => '${index++}. $item').join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 0.0),
      child: AiMessageRenderer(
        text: listMarkdown,
        wrapInSelectionArea: false,
      ),
    );
  }
}

class ComparisonTableWidget extends StatelessWidget {
  final ComparisonTableNode node;
  const ComparisonTableWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    if (node.headers.isEmpty && node.rows.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF151515), // Deep sleek background
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: constraints.maxWidth,
                ),
                child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder(
                borderRadius: BorderRadius.circular(16),
                horizontalInside: BorderSide(
                    color: Colors.white.withValues(alpha: 0.05), width: 1),
                verticalInside: BorderSide(
                    color: Colors.white.withValues(alpha: 0.02), width: 1),
              ),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary.withValues(alpha: 0.15),
                        Theme.of(context).colorScheme.primary.withValues(alpha: 0.03),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  children: node.headers
                      .map((h) => Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24.0, vertical: 16.0),
                            child: Text(
                              h,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                                fontSize: 15,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ))
                      .toList(),
                ),
                ...node.rows.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final row = entry.value;
                  return TableRow(
                    decoration: BoxDecoration(
                      color: idx % 2 == 0
                          ? Colors.transparent
                          : Colors.white.withValues(alpha: 0.02),
                    ),
                    children: row.asMap().entries.map((cellEntry) {
                      final cIdx = cellEntry.key;
                      final cell = cellEntry.value;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24.0, vertical: 16.0),
                        child: Text(
                          cell.toString(),
                          style: TextStyle(
                            color: cIdx == 0
                                ? Colors.white.withValues(alpha: 0.95)
                                : Colors.white.withValues(alpha: 0.75),
                            fontWeight: cIdx == 0
                                ? FontWeight.w600
                                : FontWeight.normal,
                            fontSize: 14,
                            height: 1.5,
                          ),
                        ),
                      );
                    }).toList(),
                  );
                }),
              ],
            ),
          ),
        );
       },
      ),
     ),
    );
  }
}

class CodeBlockWidget extends StatelessWidget {
  final CodeBlockNode node;
  const CodeBlockWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    String language = node.language;
    if (language.isEmpty) language = 'plaintext';

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 16.0),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0D0D), // Sleek ChatGPT dark background
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF212121), // Sleek header
              border: Border(
                bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05))
              )
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '</> ',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 12,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      language.toLowerCase(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                _CopyButton(text: node.code),
              ],
            ),
          ),
          // Code Content
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableHighlightView(
              node.code,
              padding: const EdgeInsets.all(16),
              language: language,
              theme: Map<String, TextStyle>.from(atomOneDarkTheme)
                ..['root'] = const TextStyle(
                  backgroundColor: Colors.transparent,
                  color: Color(0xffabb2bf),
                ),
              textStyle: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  
  const _CopyButton({super.key, required this.text});

  @override
  __CopyButtonState createState() => __CopyButtonState();
}

class __CopyButtonState extends State<_CopyButton> {
  bool _copied = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.text));
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: _copy,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.all(4.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _copied ? Icons.check : Icons.copy_outlined,
              size: 14,
              color: _copied ? Colors.green : Colors.white70,
            ),
            const SizedBox(width: 4),
            Text(
              _copied ? "Copied" : "Copy code",
              style: TextStyle(
                color: _copied ? Colors.green : Colors.white70,
                fontSize: 12,
              ),
            )
          ],
        ),
      ),
    );
  }
}

/// News story card: image mosaic (hero + up to two thumbnails) with a colour-coded category tag,
/// source with favicon and relative time, headline, short summary and a "Read full story" link.
/// Images that fail to load are retried through our own proxy and dropped if they still fail, so a
/// card never shows an empty image area.
class NewsCardWidget extends StatefulWidget {
  final NewsCardNode node;
  const NewsCardWidget({super.key, required this.node});

  @override
  State<NewsCardWidget> createState() => _NewsCardWidgetState();
}

class _NewsCardWidgetState extends State<NewsCardWidget> {
  bool _hovered = false;
  final Set<String> _failed = {};

  NewsCardNode get node => widget.node;

  static String _domain(String s) {
    final m = RegExp(r'(?:https?://)?(?:www\.)?([^/?#]+)').firstMatch(s.trim());
    return (m?.group(1) ?? s).toLowerCase();
  }

  /// Unique original image URLs (the same picture often comes back with different query strings).
  List<String> get _imageUrls {
    final seen = <String>{};
    final out = <String>[];
    for (final u in [if (node.imageUrl != null) node.imageUrl!, ...node.imageUrls]) {
      if (u.isEmpty || !u.startsWith('http')) continue;
      final uri = Uri.tryParse(u);
      final key = uri == null ? u : '${uri.host}${uri.path}'.toLowerCase();
      if (seen.add(key)) out.add(u);
    }
    return out.where((u) => !_failed.contains(u)).take(3).toList();
  }

  /// Drop a trailing " - The Economic Times" / " | India Today" that just repeats the source.
  String get _title {
    var t = node.title.trim();
    final stem = _domain(node.source.isNotEmpty ? node.source : (node.url ?? '')).split('.').first.replaceAll('-', '');
    for (var i = 0; i < 2; i++) {
      final m = RegExp(r'^(.*\S)\s+[-|–—]\s+([^-|–—]{2,48})$').firstMatch(t);
      if (m == null) break;
      final suffix = m.group(2)!.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (stem.length > 3 && (suffix.contains(stem) || stem.contains(suffix))) {
        t = m.group(1)!;
      } else {
        break;
      }
    }
    return t;
  }

  static Color _categoryColor(String? category) {
    final c = (category ?? '').toLowerCase();
    if (c.contains('polit') || c.contains('election') || c.contains('govern')) return const Color(0xFFF87171);
    if (c.contains('business') || c.contains('econom') || c.contains('market') || c.contains('financ')) return const Color(0xFFFBBF24);
    if (c.contains('tech') || c.contains('ai') || c.contains('science')) return const Color(0xFF7B8CDE);
    if (c.contains('sport') || c.contains('cricket') || c.contains('football')) return const Color(0xFF4ADE80);
    if (c.contains('health') || c.contains('medic')) return const Color(0xFF38BDF8);
    if (c.contains('world') || c.contains('international') || c.contains('global')) return const Color(0xFFA78BFA);
    if (c.contains('local') || c.contains('city') || c.contains('crime')) return const Color(0xFFFB923C);
    if (c.contains('entertain') || c.contains('film') || c.contains('culture')) return const Color(0xFFF472B6);
    return Colors.white70;
  }

  String _relativeTime(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return '';
    final dt = DateTime.tryParse(dateStr)?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d').format(dt);
  }

  void _openUrl() async {
    final rawUrl = node.url;
    if (rawUrl == null || rawUrl.isEmpty) return;
    try {
      await launchUrl(Uri.parse(rawUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open article')));
      }
    }
  }

  void _markFailed(String url) {
    if (!mounted || _failed.contains(url)) return;
    setState(() => _failed.add(url));
  }

  Widget _image(String url, List<String> all, {required BorderRadius radius}) {
    return GestureDetector(
      onTap: () => _openFullScreenGallery(
        context,
        [for (final u in all) {'url': u, 'alt': node.title}],
        all.indexOf(url),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: HoverZoomWrapper(child: _NewsImage(url: url, onFailed: () => _markFailed(url))),
      ),
    );
  }

  Widget _mosaic(List<String> images, Color accent) {
    const gap = 4.0;
    const r = Radius.circular(18);
    final hero = Stack(
      fit: StackFit.expand,
      children: [
        _image(images.first, images,
            radius: BorderRadius.only(topLeft: r, topRight: images.length == 1 ? r : Radius.zero)),
        // Soft fade so the category tag reads on any photo.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.only(topLeft: r, topRight: images.length == 1 ? r : Radius.zero),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Colors.black.withValues(alpha: 0.45), Colors.transparent],
              ),
            ),
          ),
        ),
        if (node.category != null && node.category!.isNotEmpty)
          Positioned(top: 12, left: 12, child: _CategoryTag(label: node.category!, color: accent, onImage: true)),
      ],
    );
    return SizedBox(
      height: 210,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 2, child: hero),
          if (images.length == 2) ...[
            const SizedBox(width: gap),
            Expanded(child: _image(images[1], images, radius: const BorderRadius.only(topRight: r))),
          ],
          if (images.length >= 3) ...[
            const SizedBox(width: gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _image(images[1], images, radius: const BorderRadius.only(topRight: r))),
                  const SizedBox(height: gap),
                  Expanded(child: _image(images[2], images, radius: BorderRadius.zero)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUrl = node.url != null && node.url!.isNotEmpty;
    final images = _imageUrls;
    final accent = _categoryColor(node.category);
    final domain = _domain(node.source.isNotEmpty ? node.source : (node.url ?? ''));
    final when = _relativeTime(node.publishedAt);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: hasUrl ? SystemMouseCursors.click : MouseCursor.defer,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
          decoration: BoxDecoration(
            color: const Color(0xFF161618),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: _hovered ? 0.16 : 0.07)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: _hovered ? 0.45 : 0.25),
                blurRadius: _hovered ? 28 : 14,
                offset: Offset(0, _hovered ? 10 : 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: hasUrl ? _openUrl : null,
              child: _withAccentEdge(
                images.isEmpty ? accent : null,
                Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (images.isNotEmpty) _mosaic(images, accent),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Source · time (+ tag here when there is no picture to put it on)
                              Row(
                                children: [
                                  if (domain.isNotEmpty) ...[
                                    _Favicon(domain: domain),
                                    const SizedBox(width: 8),
                                  ],
                                  Flexible(
                                    child: Text(
                                      domain.isNotEmpty ? domain : node.source,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.75)),
                                    ),
                                  ),
                                  if (when.isNotEmpty)
                                    Text('  ·  $when',
                                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.4))),
                                  const Spacer(),
                                  if (images.isEmpty && node.category != null && node.category!.isNotEmpty)
                                    _CategoryTag(label: node.category!, color: accent),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w700, height: 1.35, color: Colors.white, letterSpacing: -0.2),
                              ),
                              if (node.summary.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  node.summary,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, height: 1.55, color: Colors.white.withValues(alpha: 0.6)),
                                ),
                              ],
                              if (hasUrl) ...[
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Text('Read full story',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: accent)),
                                    const SizedBox(width: 6),
                                    AnimatedSlide(
                                      duration: const Duration(milliseconds: 150),
                                      offset: Offset(_hovered ? 0.35 : 0, 0),
                                      child: Icon(Icons.arrow_forward_rounded, size: 16, color: accent),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Text-only stories get a coloured edge instead of an empty picture area.
  Widget _withAccentEdge(Color? accent, Widget content) {
    if (accent == null) return content;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 4, color: accent.withValues(alpha: 0.85)),
          Expanded(child: content),
        ],
      ),
    );
  }
}

class _CategoryTag extends StatelessWidget {
  final String label;
  final Color color;
  final bool onImage;
  const _CategoryTag({required this.label, required this.color, this.onImage = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: onImage ? Colors.black.withValues(alpha: 0.55) : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: onImage ? 0.9 : 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label.toUpperCase(),
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: onImage ? Colors.white : color)),
        ],
      ),
    );
  }
}

/// Publisher icon (Google's favicon service, loaded through our image proxy for CORS).
class _Favicon extends StatelessWidget {
  final String domain;
  const _Favicon({required this.domain});

  @override
  Widget build(BuildContext context) {
    final icon = 'https://www.google.com/s2/favicons?domain=$domain&sz=64';
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.network(
        '${ApiClient.baseUrl}/media/proxy?url=${Uri.encodeComponent(icon)}',
        width: 16,
        height: 16,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Icon(Icons.public, size: 16, color: Colors.white.withValues(alpha: 0.4)),
      ),
    );
  }
}

/// One news photo: wsrv.nl first (resized), then our own /media/proxy, then reports failure.
class _NewsImage extends StatefulWidget {
  final String url;
  final VoidCallback onFailed;
  const _NewsImage({required this.url, required this.onFailed});

  @override
  State<_NewsImage> createState() => _NewsImageState();
}

class _NewsImageState extends State<_NewsImage> {
  int _attempt = 0;

  String get _src {
    final clean = (widget.url.contains('?utm_') || widget.url.contains('&utm_')) ? widget.url.split('?').first : widget.url;
    final enc = Uri.encodeComponent(clean);
    return _attempt == 0
        ? 'https://wsrv.nl/?url=$enc&w=900&h=500&fit=cover&output=jpg'
        : '${ApiClient.baseUrl}/media/proxy?url=$enc';
  }

  @override
  Widget build(BuildContext context) {
    return Image.network(
      _src,
      key: ValueKey(_src),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : Container(color: Colors.white.withValues(alpha: 0.04)),
      errorBuilder: (_, __, ___) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_attempt == 0) {
            setState(() => _attempt = 1);
          } else {
            widget.onFailed();
          }
        });
        return Container(color: Colors.white.withValues(alpha: 0.04));
      },
    );
  }
}


class TimelineWidget extends StatelessWidget {
  final TimelineNode node;
  const TimelineWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: node.events.map((event) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: const BoxDecoration(
                          color: Colors.blue, shape: BoxShape.circle),
                    ),
                    Container(
                        width: 2,
                        height: 50,
                        color: Colors.blue.withValues(alpha: 0.3)),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(event['time'] ?? '',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey)),
                      const SizedBox(height: 4),
                      Text(event['title'] ?? '',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(event['description'] ?? '',
                          style: const TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class AccordionWidget extends StatelessWidget {
  final AccordionNode node;
  const AccordionWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 8.0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.3)),
      ),
      child: ExpansionTile(
        title: Text(node.title,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 16.0),
            child: AiMessageRenderer(
              text: node.content,
              wrapInSelectionArea: false,
            ),
          ),
        ],
      ),
    );
  }
}

class ImageGalleryWidget extends StatelessWidget {
  final ImageGalleryNode node;
  const ImageGalleryWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    if (node.images.isEmpty) return const SizedBox.shrink();
    if (node.layout == 'bento' && node.images.length >= 3) {
      return _BentoGalleryWidget(images: node.images);
    }
    if (node.images.length == 1) {
      return _SingleImageGalleryWidget(image: node.images.first);
    }
    return _CarouselGalleryWidget(images: node.images);
  }
}

class _SingleImageGalleryWidget extends StatelessWidget {
  final Map<String, String> image;
  const _SingleImageGalleryWidget({required this.image});

  String? _proxiedImage(String? url) {
    if (url == null || url.isEmpty) return null;

    // Clean Wikipedia/Wikimedia URLs to avoid wsrv.nl cache corruption or encoding bugs
    String cleanUrl = url;
    if (cleanUrl.contains('?utm_') || cleanUrl.contains('&utm_')) {
      cleanUrl = cleanUrl.split('?').first;
    }

    final encoded = Uri.encodeComponent(cleanUrl);
    // Remove strict crop (fit=cover) and height limits so it scales proportionally
    return 'https://wsrv.nl/?url=$encoded&w=800&output=jpg';
  }

  @override
  Widget build(BuildContext context) {
    final url = _proxiedImage(image['url']);
    if (url == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: GestureDetector(
        onTap: () => _openFullScreenGallery(context, [image], 0),
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxHeight: 400, maxWidth: double.infinity),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: HoverZoomWrapper(
              child: Image.network(
                url,
                fit: BoxFit.contain, // Prevents overly cropping
                errorBuilder: (_, __, ___) => Container(
                  height: 200,
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  child: const Center(
                      child: Icon(Icons.broken_image, color: Colors.grey)),
                ),
                loadingBuilder: (_, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    height: 200,
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: const Center(
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CarouselGalleryWidget extends StatelessWidget {
  final List<Map<String, String>> images;
  const _CarouselGalleryWidget({required this.images});

  String? _proxiedImage(String? url) {
    if (url == null || url.isEmpty) return null;

    // Clean Wikipedia/Wikimedia URLs to avoid wsrv.nl cache corruption or encoding bugs
    String cleanUrl = url;
    if (cleanUrl.contains('?utm_') || cleanUrl.contains('&utm_')) {
      cleanUrl = cleanUrl.split('?').first;
    }

    final encoded = Uri.encodeComponent(cleanUrl);
    return 'https://wsrv.nl/?url=$encoded&w=500&h=500&fit=cover&output=jpg';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 12.0;
          // Calculate item width to fit exactly 3 items perfectly in the available constraints
          final itemWidth = (constraints.maxWidth - (gap * 2)) / 3.0;
          // Keep the images perfectly square based on the calculated dynamic width
          final itemHeight = itemWidth;

          return SizedBox(
            height: itemHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (context, index) => const SizedBox(width: gap),
              itemBuilder: (context, index) {
                final img = images[index];
                final url = _proxiedImage(img['url']);
                if (url == null) return const SizedBox.shrink();

                return GestureDetector(
                  onTap: () => _openFullScreenGallery(context, images, index),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: HoverZoomWrapper(
                      child: Image.network(
                        url,
                        height: itemHeight,
                        width: itemWidth,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: itemWidth,
                          height: itemHeight,
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          child: const Center(
                              child:
                                  Icon(Icons.broken_image, color: Colors.grey)),
                        ),
                        loadingBuilder: (_, child, progress) {
                          if (progress == null) return child;
                          return Container(
                            height: itemHeight,
                            width: itemWidth,
                            color:
                                Theme.of(context).colorScheme.surfaceContainer,
                            child: const Center(
                                child:
                                    CircularProgressIndicator(strokeWidth: 2)),
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _BentoGalleryWidget extends StatelessWidget {
  final List<Map<String, String>> images;
  const _BentoGalleryWidget({required this.images});

  String? _proxiedImage(String? url, {int w = 800, int h = 600}) {
    if (url == null || url.isEmpty) return null;

    String cleanUrl = url;
    if (cleanUrl.contains('?utm_') || cleanUrl.contains('&utm_')) {
      cleanUrl = cleanUrl.split('?').first;
    }

    final encoded = Uri.encodeComponent(cleanUrl);
    return 'https://wsrv.nl/?url=$encoded&w=$w&h=$h&fit=cover&output=jpg';
  }

  Widget _buildImage(BuildContext context, int index, int width, int height) {
    final img = images[index];
    final url = _proxiedImage(img['url'], w: width, h: height);
    if (url == null) return const SizedBox.shrink();

    return GestureDetector(
      onTap: () => _openFullScreenGallery(context, images, index),
      child: HoverZoomWrapper(
        child: Image.network(
          url,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, __, ___) => Container(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: const Center(
                child: Icon(Icons.broken_image, color: Colors.grey)),
          ),
          loadingBuilder: (_, child, progress) {
            if (progress == null) return child;
            return Container(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: const Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remainingCount = images.length - 3;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: SizedBox(
        height: 400,
        child: Row(
          children: [
            Expanded(
              flex: 2,
              child: ClipRRect(
                borderRadius:
                    const BorderRadius.horizontal(left: Radius.circular(12)),
                child: _buildImage(context, 0, 800, 700),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 1,
              child: Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(
                          topRight: Radius.circular(12)),
                      child: _buildImage(context, 1, 400, 350),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(
                          bottomRight: Radius.circular(12)),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildImage(context, 2, 400, 350),
                          if (remainingCount > 0)
                            Positioned(
                              bottom: 8,
                              right: 8,
                              child: GestureDetector(
                                onTap: () =>
                                    _openFullScreenGallery(context, images, 2),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '+$remainingCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HeaderWidget extends StatelessWidget {
  final HeaderNode node;
  const HeaderWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24.0, horizontal: 16.0),
      margin: const EdgeInsets.symmetric(vertical: 16.0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primaryContainer,
            theme.colorScheme.primary.withValues(alpha: 0.1)
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border:
            Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (node.userName.isNotEmpty)
            Text(
              'Hi ${node.userName}, here is your dashboard',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            node.title,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class CardWidget extends StatelessWidget {
  final CardNode node;
  const CardWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.2)),
      ),
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min, // shrink-wrap contents
          children: [
            Text(
              node.title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              node.description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                height: 1.4,
              ),
            ),
            if (node.tags.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: node.tags
                    .map((tag) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondaryContainer
                                .withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ]
          ],
        ),
      ),
    );
  }
}

class GridWidget extends StatelessWidget {
  final GridNode node;
  const GridWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Responsive layout: fallback to 1 column if too narrow
          final isNarrow = constraints.maxWidth < 600;
          final columns = isNarrow ? 1 : node.columns;
          const spacing = 12.0;

          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: node.items.map((item) {
              final childWidth =
                  (constraints.maxWidth - (spacing * (columns - 1))) / columns;
              return SizedBox(
                width: columns == 1 ? constraints.maxWidth : childWidth,
                child: PresentationRegistry.buildWidget(context, item),
              );
            }).toList(),
          );
        },
      ),
    );
  }
}

class SectionWidget extends StatelessWidget {
  final SectionNode node;
  const SectionWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 24,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  node.title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AiMessageRenderer(
            text: node.content,
            wrapInSelectionArea: false,
          ),
        ],
      ),
    );
  }
}

class EventCardWidget extends ConsumerWidget {
  final EventCardNode node;
  const EventCardWidget({super.key, required this.node});

  String _formatDate(String isoString) {
    if (isoString.isEmpty) return '';
    try {
      final dt = DateTime.parse(isoString).toLocal();
      return DateFormat('MMM d, yyyy • h:mm a').format(dt);
    } catch (_) {
      return isoString;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 4),
          )
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.indigoAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.event,
                    color: Colors.indigoAccent, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.title.isEmpty ? 'Untitled Event' : node.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatDate(node.startTime)} - ${_formatDate(node.endTime).split('•').last.trim()}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (node.eventId != null && node.eventId!.isNotEmpty) ...[
                IconButton(
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => _EditEventDialog(node: node),
                    );
                  },
                  icon: const Icon(Icons.edit_outlined,
                      color: Colors.blueAccent, size: 20),
                  tooltip: 'Edit Event',
                ),
                IconButton(
                  onPressed: () async {
                    try {
                      await ref
                          .read(apiClientProvider)
                          .deleteCalendarEvent(node.eventId!);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Event deleted successfully.')),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Failed to delete event.')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.delete_outline,
                      color: Colors.redAccent, size: 20),
                  tooltip: 'Delete Event',
                ),
              ],
              const SizedBox(width: 8),
              if (node.link != null && node.link!.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () async {
                    final url = Uri.parse(node.link!);
                    if (await canLaunchUrl(url)) {
                      await launchUrl(url);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                  ),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('View in Calendar',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class GeneratedImageCardWidget extends StatelessWidget {
  final GeneratedImageNode node;
  const GeneratedImageCardWidget({super.key, required this.node});

  @override
  Widget build(BuildContext context) {
    if (node.url.isEmpty) {
      return const SizedBox.shrink();
    }

    // Convert relative backend URL to full absolute URL
    // e.g., /api/v1/media/generated/... -> http://localhost:8000/...
    const String baseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://localhost:8000');
    final String fullUrl = node.url.startsWith('/') ? '$baseUrl${node.url}' : node.url;

    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: 0.5,
        child: Container(
          margin: const EdgeInsets.only(top: 16, bottom: 24),
          decoration: BoxDecoration(
            color: const Color(0xFF141414), // Matches bento aesthetic
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1.0,
                child: GestureDetector(
                  onTap: () {
                    _openFullScreenGallery(context, [{'url': fullUrl, 'caption': node.prompt}], 0);
                  },
                  child: HoverZoomWrapper(
                    child: Image.network(
                      fullUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                    return Container(
                      color: const Color(0xFF1C1C1C),
                      child: const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.broken_image, color: Colors.white54, size: 48),
                            SizedBox(height: 12),
                            Text('Failed to load image', style: TextStyle(color: Colors.white54)),
                          ],
                        ),
                      ),
                    );
                  },
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Container(
                      color: const Color(0xFF1C1C1C),
                      child: Center(
                        child: CircularProgressIndicator(
                          value: loadingProgress.expectedTotalBytes != null
                              ? loadingProgress.cumulativeBytesLoaded / (loadingProgress.expectedTotalBytes ?? 1)
                              : null,
                          color: Colors.white54,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
              if (node.prompt.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: const Color(0xFF141414),
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome, color: Colors.white54, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          node.prompt,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            fontStyle: FontStyle.italic,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditEventDialog extends ConsumerStatefulWidget {
  final EventCardNode node;
  const _EditEventDialog({required this.node});

  @override
  ConsumerState<_EditEventDialog> createState() => _EditEventDialogState();
}

class _EditEventDialogState extends ConsumerState<_EditEventDialog> {
  late TextEditingController _titleController;
  late TextEditingController _descController;
  late DateTime _start;
  late DateTime _end;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.title);
    _descController = TextEditingController();
    try {
      _start = DateTime.parse(widget.node.startTime).toLocal();
    } catch (_) {
      _start = DateTime.now();
    }
    try {
      _end = DateTime.parse(widget.node.endTime).toLocal();
    } catch (_) {
      _end = DateTime.now().add(const Duration(hours: 1));
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null) return;

    if (!mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return;

    setState(() {
      final newDt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      if (isStart) {
        _start = newDt;
        if (_end.isBefore(_start)) {
          _end = _start.add(const Duration(hours: 1));
        }
      } else {
        _end = newDt;
      }
    });
  }

  Future<void> _save() async {
    setState(() => _isLoading = true);
    try {
      final updates = <String, dynamic>{
        'summary': _titleController.text.trim(),
        'start_time': _start.toUtc().toIso8601String(),
        'end_time': _end.toUtc().toIso8601String(),
      };
      if (_descController.text.trim().isNotEmpty) {
        updates['description'] = _descController.text.trim();
      }
      
      await ref.read(apiClientProvider).updateCalendarEvent(widget.node.eventId!, updates);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      title: const Text('Edit Event', style: TextStyle(color: Colors.white)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _titleController,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Event Title',
                labelStyle: TextStyle(color: Colors.white70),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.blueAccent)),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descController,
              style: const TextStyle(color: Colors.white),
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Description (Optional)',
                labelStyle: TextStyle(color: Colors.white70),
                enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Colors.blueAccent)),
              ),
            ),
            const SizedBox(height: 24),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Start Time', style: TextStyle(color: Colors.white70, fontSize: 13)),
              subtitle: Text(DateFormat('MMM d, yyyy • h:mm a').format(_start), style: const TextStyle(color: Colors.white)),
              trailing: const Icon(Icons.calendar_today, color: Colors.blueAccent, size: 20),
              onTap: () => _pickDateTime(true),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('End Time', style: TextStyle(color: Colors.white70, fontSize: 13)),
              subtitle: Text(DateFormat('MMM d, yyyy • h:mm a').format(_end), style: const TextStyle(color: Colors.white)),
              trailing: const Icon(Icons.calendar_today, color: Colors.blueAccent, size: 20),
              onTap: () => _pickDateTime(false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
        ),
        ElevatedButton(
          onPressed: _isLoading ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.blueAccent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: _isLoading 
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) 
            : const Text('Save'),
        ),
      ],
    );
  }
}
