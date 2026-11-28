import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Sankey flow diagram: nodes in columns (bar height = volume) joined by ribbons whose thickness is
/// the flow between them. Hover a ribbon for "A → B (value)"; pick a node chip (or tap a node) to
/// highlight every path through it.
///
/// JSON: {title, subtitle?, unit?, stats?:[{label, value}], columns?:[names],
///        nodes:[{id, label, column?, color?}], links:[{source, target, value}]}
class SankeyBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const SankeyBlock({super.key, required this.data, this.embedded = false});

  @override
  State<SankeyBlock> createState() => _SankeyBlockState();
}

class _SNode {
  final String id, label;
  final Color color;
  int column = 0;
  double value = 0;
  Rect rect = Rect.zero;
  _SNode(this.id, this.label, this.color);
}

class _SLink {
  final int s, t;
  final double value;
  Path band = Path();
  _SLink(this.s, this.t, this.value);
}

class _SankeyBlockState extends State<SankeyBlock> {
  static const double _height = 380;
  static const double _nodeW = 14;
  static const double _gap = 14;
  static const double _top = 34; // room for column headers

  late final List<_SNode> _nodes;
  late final List<_SLink> _links;
  late final int _columns;
  late final String _unit;
  late final List<String> _columnNames;
  int? _hoverLink;
  int? _focusNode; // highlight paths through this node
  double _laidOutFor = -1;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    _unit = asText(d['unit']);
    _columnNames = [for (final c in (d['columns'] is List ? d['columns'] as List : const [])) c.toString()];
    final index = <String, int>{};
    final rawNodes = asMapList(d['nodes'], max: 40);
    _nodes = [];
    for (final n in rawNodes) {
      final id = asText(n['id'] ?? n['label']);
      if (id.isEmpty || index.containsKey(id)) continue;
      index[id] = _nodes.length;
      _nodes.add(_SNode(id, asText(n['label'], id), seriesColor(_nodes.length, n['color']?.toString())));
    }
    _links = [
      for (final l in asMapList(d['links'], max: 120))
        if (index[asText(l['source'])] != null && index[asText(l['target'])] != null && (asDouble(l['value']) ?? 0) > 0)
          _SLink(index[asText(l['source'])]!, index[asText(l['target'])]!, asDouble(l['value'])!),
    ];

    // Columns: explicit, else longest path from the sources.
    final explicit = <int, int>{};
    for (final n in rawNodes) {
      final i = index[asText(n['id'] ?? n['label'])];
      final c = asDouble(n['column']);
      if (i != null && c != null) explicit[i] = c.round();
    }
    for (var i = 0; i < _nodes.length; i++) {
      _nodes[i].column = explicit[i] ?? 0;
    }
    if (explicit.length < _nodes.length) {
      for (var pass = 0; pass < _nodes.length; pass++) {
        var changed = false;
        for (final l in _links) {
          if (explicit.containsKey(l.t)) continue;
          if (_nodes[l.t].column <= _nodes[l.s].column) {
            _nodes[l.t].column = _nodes[l.s].column + 1;
            changed = true;
          }
        }
        if (!changed) break;
      }
    }
    _columns = _nodes.fold<int>(0, (m, n) => math.max(m, n.column)) + 1;
    for (var i = 0; i < _nodes.length; i++) {
      final inflow = _links.where((l) => l.t == i).fold<double>(0, (s, l) => s + l.value);
      final outflow = _links.where((l) => l.s == i).fold<double>(0, (s, l) => s + l.value);
      _nodes[i].value = math.max(inflow, outflow);
    }
  }

  void _layout(double width) {
    if (_laidOutFor == width) return;
    _laidOutFor = width;
    const pad = 16.0;
    const usableH = _height - _top - pad;
    // One scale for every column so ribbon widths are comparable.
    var k = double.infinity;
    for (var c = 0; c < _columns; c++) {
      final col = _nodes.where((n) => n.column == c).toList();
      final total = col.fold<double>(0, (s, n) => s + n.value);
      if (total > 0) k = math.min(k, (usableH - _gap * (col.length - 1)) / total);
    }
    if (!k.isFinite) k = 1;
    double colX(int c) => _columns == 1 ? pad : pad + c * (width - 2 * pad - _nodeW) / (_columns - 1);
    for (var c = 0; c < _columns; c++) {
      final col = _nodes.where((n) => n.column == c).toList();
      final total = col.fold<double>(0, (s, n) => s + math.max(4, n.value * k)) + _gap * (col.length - 1);
      var y = _top + (usableH - total) / 2;
      for (final n in col) {
        final h = math.max(4.0, n.value * k);
        n.rect = Rect.fromLTWH(colX(c), y, _nodeW, h);
        y += h + _gap;
      }
    }
    // Ribbons: stack outflows / inflows in the order of the other end's position.
    final outY = {for (var i = 0; i < _nodes.length; i++) i: _nodes[i].rect.top};
    final inY = {for (var i = 0; i < _nodes.length; i++) i: _nodes[i].rect.top};
    final ordered = [..._links]..sort((a, b) => _nodes[a.t].rect.top.compareTo(_nodes[b.t].rect.top));
    final sourceTop = <_SLink, double>{};
    for (final l in ordered) {
      sourceTop[l] = outY[l.s]!;
      outY[l.s] = outY[l.s]! + l.value * k;
    }
    final byS = [..._links]..sort((a, b) => _nodes[a.s].rect.top.compareTo(_nodes[b.s].rect.top));
    for (final l in byS) {
      final h = l.value * k;
      final y0 = sourceTop[l]!, y1 = inY[l.t]!;
      inY[l.t] = y1 + h;
      final x0 = _nodes[l.s].rect.right, x1 = _nodes[l.t].rect.left;
      final mx = (x0 + x1) / 2;
      l.band = Path()
        ..moveTo(x0, y0)
        ..cubicTo(mx, y0, mx, y1, x1, y1)
        ..lineTo(x1, y1 + h)
        ..cubicTo(mx, y1 + h, mx, y0 + h, x0, y0 + h)
        ..close();
    }
  }

  /// Links on any path through [node] (upstream and downstream).
  Set<int> _pathLinks(int node) {
    final result = <int>{};
    void walk(int n, bool down) {
      for (var i = 0; i < _links.length; i++) {
        final l = _links[i];
        if ((down ? l.s : l.t) == n && result.add(i)) walk(down ? l.t : l.s, down);
      }
    }
    walk(node, true);
    walk(node, false);
    return result;
  }

  String _fmt(double v) => '${formatNum(v)}${_unit.isEmpty ? '' : ' $_unit'}';

  @override
  Widget build(BuildContext context) {
    if (_nodes.isEmpty || _links.isEmpty) {
      return Text('No flows to draw', style: AppText.caption.copyWith(color: AppColors.textTertiary));
    }
    final stats = asMapList(widget.data['stats'], max: 4);
    // Chips: nodes of the busiest inner column (or the first column for 2-column charts).
    var chipCol = 0;
    var best = -1;
    for (var c = (_columns > 2 ? 1 : 0); c < (_columns > 2 ? _columns - 1 : 1); c++) {
      final count = _nodes.where((n) => n.column == c).length;
      if (count > best) {
        best = count;
        chipCol = c;
      }
    }
    final chipNodes = [for (var i = 0; i < _nodes.length; i++) if (_nodes[i].column == chipCol) i];
    final total = _nodes.where((n) => n.column == 0).fold<double>(0, (s, n) => s + n.value);
    final highlight = _focusNode == null ? null : _pathLinks(_focusNode!);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stats.isNotEmpty) ...[
          WidgetPanel(
            child: Wrap(
              spacing: AppSpace.xxl,
              runSpacing: AppSpace.md,
              children: [
                for (final s in stats)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(asText(s['label']), style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                      const SizedBox(height: 4),
                      Text(asText(s['value']), style: const TextStyle(fontSize: 20, color: Colors.white, fontWeight: FontWeight.w500)),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        WidgetPanel(
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(builder: (context, constraints) {
              _layout(constraints.maxWidth);
              final hovered = _hoverLink;
              return Stack(
                children: [
                  Positioned.fill(
                    child: MouseRegion(
                      onHover: (e) {
                        int? hit;
                        for (var i = _links.length - 1; i >= 0; i--) {
                          if (_links[i].band.contains(e.localPosition)) {
                            hit = i;
                            break;
                          }
                        }
                        if (hit != _hoverLink) setState(() => _hoverLink = hit);
                      },
                      onExit: (_) => setState(() => _hoverLink = null),
                      child: GestureDetector(
                        onTapUp: (d) {
                          for (var i = 0; i < _nodes.length; i++) {
                            if (_nodes[i].rect.inflate(6).contains(d.localPosition)) {
                              setState(() => _focusNode = _focusNode == i ? null : i);
                              return;
                            }
                          }
                        },
                        child: CustomPaint(
                          painter: _SankeyPainter(
                            nodes: _nodes,
                            links: _links,
                            columns: _columns,
                            columnNames: _columnNames,
                            hoverLink: hovered,
                            highlight: highlight,
                            fmt: _fmt,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (hovered != null)
                    Positioned(
                      left: AppSpace.md,
                      bottom: AppSpace.md,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceRaised.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          'Flow: ${_nodes[_links[hovered].s].label} → ${_nodes[_links[hovered].t].label} (${_fmt(_links[hovered].value)})',
                          style: AppText.caption,
                        ),
                      ),
                    ),
                ],
              );
            }),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Highlight a path', style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  _Chip(label: 'All flows (${_fmt(total)})', selected: _focusNode == null, onTap: () => setState(() => _focusNode = null)),
                  for (final i in chipNodes)
                    _Chip(
                      label: '${_nodes[i].label} (${formatNum(_nodes[i].value)})',
                      color: _nodes[i].color,
                      selected: _focusNode == i,
                      onTap: () => setState(() => _focusNode = _focusNode == i ? null : i),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color? color;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.selected, required this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.accent;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.withValues(alpha: 0.22) : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: Border.all(color: selected ? c : AppColors.border),
        ),
        child: Text(label,
            style: AppText.bodySmall.copyWith(
                color: selected ? Colors.white : AppColors.textSecondary, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
      ),
    );
  }
}

class _SankeyPainter extends CustomPainter {
  final List<_SNode> nodes;
  final List<_SLink> links;
  final int columns;
  final List<String> columnNames;
  final int? hoverLink;
  final Set<int>? highlight;
  final String Function(double) fmt;

  _SankeyPainter({
    required this.nodes,
    required this.links,
    required this.columns,
    required this.columnNames,
    required this.hoverLink,
    required this.highlight,
    required this.fmt,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Column headers.
    for (var c = 0; c < columns; c++) {
      final col = nodes.where((n) => n.column == c).toList();
      if (col.isEmpty) continue;
      final name = c < columnNames.length ? columnNames[c] : 'Stage ${c + 1}';
      final tp = TextPainter(
        text: TextSpan(
          text: name.toUpperCase(),
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Colors.white.withValues(alpha: 0.45)),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 160);
      final x = col.first.rect.left;
      tp.paint(canvas, Offset(c == columns - 1 ? x + col.first.rect.width - tp.width : x, 10));
    }

    // Ribbons.
    for (var i = 0; i < links.length; i++) {
      final l = links[i];
      final on = highlight == null || highlight!.contains(i);
      final hot = hoverLink == i;
      final a = nodes[l.s], b = nodes[l.t];
      final bounds = l.band.getBounds();
      canvas.drawPath(
        l.band,
        Paint()
          ..shader = LinearGradient(colors: [
            a.color.withValues(alpha: hot ? 0.75 : (on ? 0.42 : 0.08)),
            b.color.withValues(alpha: hot ? 0.75 : (on ? 0.42 : 0.08)),
          ]).createShader(bounds),
      );
    }

    // Nodes + labels.
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final on = highlight == null || links.asMap().entries.any((e) => highlight!.contains(e.key) && (e.value.s == i || e.value.t == i));
      canvas.drawRRect(
        RRect.fromRectAndRadius(n.rect, const Radius.circular(4)),
        Paint()..color = n.color.withValues(alpha: on ? 1 : 0.3),
      );
      final last = n.column == columns - 1;
      final tp = TextPainter(
        text: TextSpan(children: [
          TextSpan(
            text: '${n.label}\n',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: on ? 1 : 0.4)),
          ),
          TextSpan(
            text: fmt(n.value),
            style: TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: Colors.white.withValues(alpha: on ? 0.6 : 0.3)),
          ),
        ]),
        textDirection: TextDirection.ltr,
        textAlign: last ? TextAlign.right : TextAlign.left,
      )..layout(maxWidth: 150);
      final x = last ? n.rect.left - 8 - tp.width : n.rect.right + 8;
      final y = (n.rect.center.dy - tp.height / 2).clamp(28.0, size.height - tp.height - 4);
      tp.paint(canvas, Offset(x, y));
    }
  }

  @override
  bool shouldRepaint(_SankeyPainter old) => true;
}
