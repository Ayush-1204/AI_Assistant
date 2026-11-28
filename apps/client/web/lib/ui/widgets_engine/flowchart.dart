import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Flowchart: start/end pills, process boxes, decision diamonds with labelled branches,
/// input/output parallelograms and sub-process boxes, laid out top-to-bottom automatically.
/// Loops (edges back to an earlier step) are routed around the right-hand side.
///
/// JSON: {title, subtitle?, nodes:[{id, label, type?: start|end|process|decision|io|subprocess, note?}],
///        edges:[{from, to, label?}]}
class FlowchartBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const FlowchartBlock({super.key, required this.data, this.embedded = false});

  @override
  State<FlowchartBlock> createState() => _FlowchartBlockState();
}

enum _Kind { start, end, process, decision, io, subprocess }

class _FNode {
  final String id, label, note, code;
  final _Kind kind;
  int rank = 0;
  double order = 0;
  Size size = Size.zero;
  Offset center = Offset.zero;
  _FNode(this.id, this.label, this.kind, this.note, this.code);

  Rect get rect => Rect.fromCenter(center: center, width: size.width, height: size.height);
}

class _FEdge {
  final int from, to;
  final String label;
  bool back = false;
  _FEdge(this.from, this.to, this.label);
}

const _kindColors = {
  _Kind.start: Color(0xFF4ADE80),
  _Kind.end: Color(0xFFF87171),
  _Kind.process: Color(0xFF7B8CDE),
  _Kind.decision: Color(0xFFFBBF24),
  _Kind.io: Color(0xFF38BDF8),
  _Kind.subprocess: Color(0xFFA78BFA),
};

const _labelStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white, height: 1.25);

_Kind _kindOf(String raw) {
  final t = raw.toLowerCase();
  if (t.contains('start') || t.contains('begin')) return _Kind.start;
  if (t.contains('end') || t.contains('stop') || t.contains('finish') || t.contains('terminal')) return _Kind.end;
  if (t.contains('decision') || t.contains('condition') || t == 'if' || t.contains('question') || t.contains('choice')) {
    return _Kind.decision;
  }
  if (t == 'io' || t.contains('input') || t.contains('output') || t.contains('data')) return _Kind.io;
  if (t.contains('sub') || t.contains('predefined')) return _Kind.subprocess;
  return _Kind.process;
}

class _FlowchartBlockState extends State<FlowchartBlock> with SingleTickerProviderStateMixin {
  late final List<_FNode> _nodes;
  late final List<_FEdge> _edges;
  // Same 1400 ms loop as the skeleton cards: dots drifting along the arrows.
  late final AnimationController _flow =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  int? _hover;
  int? _selected;
  // Walkthrough: steps in reading order (top to bottom, left to right); null = overview.
  int? _walk;
  late final List<int> _walkOrder;
  Size _layoutSize = Size.zero;
  double _laidOutFor = -1;

  static const double _rowGap = 58;
  static const double _colGap = 34;
  static const double _pad = 24;

  @override
  void initState() {
    super.initState();
    final index = <String, int>{};
    _nodes = [];
    for (final n in asMapList(widget.data['nodes'], max: 40)) {
      final id = asText(n['id'] ?? n['label']).trim();
      if (id.isEmpty || index.containsKey(id)) continue;
      index[id] = _nodes.length;
      _nodes.add(_FNode(id, asText(n['label'], id), _kindOf(asText(n['type'], 'process')),
          asText(n['note'] ?? n['detail'] ?? n['description']), asText(n['code'] ?? n['payload'])));
    }
    _edges = [
      for (final e in asMapList(widget.data['edges'], max: 80))
        if (index[asText(e['from'] ?? e['source'])] != null && index[asText(e['to'] ?? e['target'])] != null)
          _FEdge(index[asText(e['from'] ?? e['source'])]!, index[asText(e['to'] ?? e['target'])]!, asText(e['label'])),
    ];
    _rank();
    _walkOrder = List.generate(_nodes.length, (i) => i)
      ..sort((a, b) {
        final r = _nodes[a].rank.compareTo(_nodes[b].rank);
        return r != 0 ? r : _nodes[a].order.compareTo(_nodes[b].order);
      });
  }

  void _step(int delta) => setState(() {
        final pos = _walk == null ? -1 : _walkOrder.indexOf(_walk!);
        final next = (pos + delta).clamp(0, _walkOrder.length - 1);
        _walk = _walkOrder[next];
        _selected = null;
      });

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  /// Back edges (loops) via DFS, then longest-path ranks on the remaining DAG and a few
  /// barycenter sweeps to reduce crossings.
  void _rank() {
    final n = _nodes.length;
    final out = List.generate(n, (_) => <int>[]);
    final incoming = List.filled(n, 0);
    for (var i = 0; i < _edges.length; i++) {
      out[_edges[i].from].add(i);
      incoming[_edges[i].to]++;
    }
    final state = List.filled(n, 0); // 0 new, 1 on stack, 2 done
    void dfs(int u) {
      state[u] = 1;
      for (final ei in out[u]) {
        final v = _edges[ei].to;
        if (state[v] == 1 || v == u) {
          _edges[ei].back = true;
        } else if (state[v] == 0) {
          dfs(v);
        }
      }
      state[u] = 2;
    }

    final roots = [
      for (var i = 0; i < n; i++)
        if (_nodes[i].kind == _Kind.start || incoming[i] == 0) i,
    ];
    for (final r in roots.isEmpty ? [0] : roots) {
      if (n > 0 && state[r] == 0) dfs(r);
    }
    for (var i = 0; i < n; i++) {
      if (state[i] == 0) dfs(i);
    }

    // Longest path over forward edges (Kahn order).
    final indeg = List.filled(n, 0);
    for (final e in _edges.where((e) => !e.back)) {
      indeg[e.to]++;
    }
    final queue = [for (var i = 0; i < n; i++) if (indeg[i] == 0) i];
    while (queue.isNotEmpty) {
      final u = queue.removeAt(0);
      for (final ei in out[u]) {
        final e = _edges[ei];
        if (e.back) continue;
        _nodes[e.to].rank = math.max(_nodes[e.to].rank, _nodes[u].rank + 1);
        if (--indeg[e.to] == 0) queue.add(e.to);
      }
    }

    // Order inside each rank: original order, then barycenter of parents (2 sweeps).
    for (var i = 0; i < n; i++) {
      _nodes[i].order = i.toDouble();
    }
    final maxRank = _nodes.fold<int>(0, (m, x) => math.max(m, x.rank));
    for (var sweep = 0; sweep < 2; sweep++) {
      for (var r = 1; r <= maxRank; r++) {
        final layer = [for (var i = 0; i < n; i++) if (_nodes[i].rank == r) i];
        for (final v in layer) {
          final parents = [for (final e in _edges) if (!e.back && e.to == v) _nodes[e.from].order];
          if (parents.isNotEmpty) _nodes[v].order = parents.reduce((a, b) => a + b) / parents.length + v * 1e-3;
        }
        layer.sort((a, b) => _nodes[a].order.compareTo(_nodes[b].order));
        for (var k = 0; k < layer.length; k++) {
          _nodes[layer[k]].order = k.toDouble();
        }
      }
    }
  }

  Size _measure(_FNode node) {
    final tp = TextPainter(
      text: TextSpan(text: node.label, style: _labelStyle),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 3,
      ellipsis: '…',
    )..layout(maxWidth: node.kind == _Kind.decision ? 130 : 170);
    switch (node.kind) {
      case _Kind.decision:
        return Size(math.max(130, tp.width * 1.55 + 34), math.max(78, tp.height * 1.7 + 30));
      case _Kind.start:
      case _Kind.end:
        return Size(math.max(110, tp.width + 44), math.max(42, tp.height + 22));
      case _Kind.io:
        return Size(math.max(130, tp.width + 64), math.max(46, tp.height + 26));
      default:
        return Size(math.max(120, tp.width + 36), math.max(46, tp.height + 26));
    }
  }

  void _layout(double available) {
    if (_laidOutFor == available) return;
    _laidOutFor = available;
    for (final node in _nodes) {
      node.size = _measure(node);
    }
    final maxRank = _nodes.fold<int>(0, (m, x) => math.max(m, x.rank));
    final hasBack = _edges.any((e) => e.back);
    final layers = [
      for (var r = 0; r <= maxRank; r++)
        ([for (final x in _nodes) if (x.rank == r) x]..sort((a, b) => a.order.compareTo(b.order))),
    ];
    final widest = layers.fold<double>(
        0, (m, l) => math.max(m, l.fold<double>(0, (s, x) => s + x.size.width) + _colGap * math.max(0, l.length - 1)));
    // Loops are routed around whichever side is clearer, so reserve a lane on both sides.
    final loopRoom = hasBack ? 52.0 : 0.0;
    final width = math.max(available, widest + _pad * 2 + loopRoom * 2);
    final usable = width - loopRoom * 2;
    var y = _pad;
    for (final layer in layers) {
      final rowH = layer.fold<double>(0, (m, x) => math.max(m, x.size.height));
      final rowW = layer.fold<double>(0, (s, x) => s + x.size.width) + _colGap * math.max(0, layer.length - 1);
      var x = loopRoom + (usable - rowW) / 2;
      for (final node in layer) {
        node.center = Offset(x + node.size.width / 2, y + rowH / 2);
        x += node.size.width + _colGap;
      }
      y += rowH + _rowGap;
    }
    _layoutSize = Size(width, y - _rowGap + _pad);
  }

  int? _hit(Offset p) {
    for (var i = 0; i < _nodes.length; i++) {
      if (_nodes[i].rect.inflate(4).contains(p)) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (_nodes.isEmpty) {
      return Text('No steps to draw', style: AppText.caption.copyWith(color: AppColors.textTertiary));
    }
    final focus = _walk ?? _selected;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        WidgetPanel(
          padding: EdgeInsets.zero,
          child: LayoutBuilder(builder: (context, constraints) {
            _layout(constraints.maxWidth);
            final canvas = MouseRegion(
              onHover: (e) {
                final h = _hit(e.localPosition);
                if (h != _hover) setState(() => _hover = h);
              },
              onExit: (_) => setState(() => _hover = null),
              cursor: _hover != null ? SystemMouseCursors.click : MouseCursor.defer,
              child: GestureDetector(
                onTapUp: (d) => setState(() {
                  final h = _hit(d.localPosition);
                  _selected = h == _selected ? null : h;
                  if (h != null) _walk = h; // jump the walkthrough to the tapped step
                }),
                child: AnimatedBuilder(
                  animation: _flow,
                  builder: (context, _) => CustomPaint(
                    size: _layoutSize,
                    painter: _FlowchartPainter(
                      nodes: _nodes,
                      edges: _edges,
                      hover: _hover ?? _walk ?? _selected,
                      walk: _walk,
                      phase: _flow.value,
                      width: _layoutSize.width,
                    ),
                  ),
                ),
              ),
            );
            // Wide charts scroll sideways instead of shrinking the text.
            return _layoutSize.width > constraints.maxWidth + 1
                ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: canvas)
                : canvas;
          }),
        ),
        const SizedBox(height: AppSpace.md),
        _WalkControls(
          position: _walk == null ? null : _walkOrder.indexOf(_walk!),
          total: _walkOrder.length,
          onPrev: () => _step(-1),
          onNext: () => _step(1),
          onReset: () => setState(() => _walk = null),
        ),
        if (focus != null) ...[
          const SizedBox(height: AppSpace.md),
          _StepDetails(
            index: _walkOrder.indexOf(focus) + 1,
            node: _nodes[focus],
            color: _kindColors[_nodes[focus].kind]!,
          ),
        ],
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }
}

class _FlowchartPainter extends CustomPainter {
  final List<_FNode> nodes;
  final List<_FEdge> edges;
  final int? hover;
  final int? walk;
  final double phase;
  final double width;

  _FlowchartPainter({
    required this.nodes,
    required this.edges,
    required this.hover,
    required this.walk,
    required this.phase,
    required this.width,
  });

  /// Orthogonal route with rounded corners through the given points.
  Path _route(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      final p = pts[i];
      if (i < pts.length - 1) {
        final prev = pts[i - 1], next = pts[i + 1];
        final r = math.min(10.0, math.min((p - prev).distance, (next - p).distance) / 2);
        final a = p - (p - prev) / math.max((p - prev).distance, 1e-6) * r;
        final b = p + (next - p) / math.max((next - p).distance, 1e-6) * r;
        path.lineTo(a.dx, a.dy);
        path.quadraticBezierTo(p.dx, p.dy, b.dx, b.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path;
  }

  /// Points for an edge, plus where its label goes.
  (List<Offset>, Offset) _edgePoints(_FEdge e) {
    final s = nodes[e.from], t = nodes[e.to];
    final sr = s.rect, tr = t.rect;
    if (e.back) {
      // Go round the side the loop starts on, so it never runs behind a neighbouring box.
      final left = sr.center.dx < width / 2;
      final x = left ? 24.0 : width - 24;
      final start = Offset(left ? sr.left : sr.right, sr.center.dy);
      final end = Offset(left ? tr.left : tr.right, tr.center.dy);
      return ([start, Offset(x, start.dy), Offset(x, end.dy), end], Offset(start.dx + (left ? -18 : 18), sr.center.dy - 12));
    }
    final dx = tr.center.dx - sr.center.dx;
    if (s.kind == _Kind.decision && dx.abs() > 12) {
      // Branch out of the diamond's side vertex, then drop into the target.
      final start = Offset(dx < 0 ? sr.left : sr.right, sr.center.dy);
      final end = Offset(tr.center.dx, tr.top);
      return ([start, Offset(end.dx, start.dy), end], Offset((start.dx + end.dx) / 2, start.dy - 12));
    }
    final start = Offset(sr.center.dx, sr.bottom);
    // Target sits (almost) underneath: drop straight in instead of a small S-kink.
    if (start.dx > tr.left + 10 && start.dx < tr.right - 10) {
      return ([start, Offset(start.dx, tr.top)], Offset(start.dx + 14, start.dy + 12));
    }
    final end = Offset(tr.center.dx, tr.top);
    final midY = start.dy + math.min(_FlowchartBlockStateGap.rowGap / 2, (end.dy - start.dy) / 2);
    final pts = (start.dx - end.dx).abs() < 1 ? [start, end] : [start, Offset(start.dx, midY), Offset(end.dx, midY), end];
    return (pts, Offset(start.dx + 14, start.dy + 12));
  }

  void _arrowHead(Canvas canvas, Offset tip, Offset from, Paint paint) {
    final dir = (tip - from) / math.max((tip - from).distance, 1e-6);
    final normal = Offset(-dir.dy, dir.dx);
    final base = tip - dir * 9;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(base.dx + normal.dx * 5, base.dy + normal.dy * 5)
      ..lineTo(base.dx - normal.dx * 5, base.dy - normal.dy * 5)
      ..close();
    canvas.drawPath(path, paint);
  }

  void _label(Canvas canvas, String text, Offset at, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 120);
    final rect = Rect.fromCenter(center: at, width: tp.width + 14, height: tp.height + 6);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), Paint()..color = const Color(0xFF121214));
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(10)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = color.withValues(alpha: 0.5),
    );
    tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
  }

  Path _shape(_FNode n) {
    final r = n.rect;
    switch (n.kind) {
      case _Kind.start:
      case _Kind.end:
        return Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)));
      case _Kind.decision:
        return Path()
          ..moveTo(r.center.dx, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..close();
      case _Kind.io:
        const k = 14.0;
        return Path()
          ..moveTo(r.left + k, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.right - k, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..close();
      default:
        return Path()..addRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Edges first, under the shapes.
    for (final e in edges) {
      final related = hover != null && (e.from == hover || e.to == hover);
      final dim = hover != null && !related;
      final color = e.back ? const Color(0xFFFBBF24) : Colors.white;
      final (pts, labelAt) = _edgePoints(e);
      final path = _route(pts);
      final base = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = related ? 2.2 : 1.6
        ..color = color.withValues(alpha: dim ? 0.12 : (related ? 0.85 : 0.35));
      if (walk != null && e.to == walk && !dim) {
        // The arrow into the current walkthrough step: marching dashes.
        final ants = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = const Color(0xFF7B8CDE);
        for (final m in path.computeMetrics()) {
          for (double d = -12 + phase * 12; d < m.length; d += 12) {
            if (d + 6 > 0) canvas.drawPath(m.extractPath(math.max(0, d), math.min(d + 6, m.length)), ants);
          }
        }
      } else if (e.back) {
        // Dashed loop-back.
        for (final m in path.computeMetrics()) {
          for (double d = 0; d < m.length; d += 10) {
            canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), base);
          }
        }
      } else {
        canvas.drawPath(path, base);
      }
      // Flow: small dots drifting toward the arrow.
      if (!dim) {
        final dot = Paint()..color = (e.back ? color : const Color(0xFF7B8CDE)).withValues(alpha: related ? 0.95 : 0.6);
        for (final m in path.computeMetrics()) {
          for (double d = phase * 28; d < m.length - 8; d += 28) {
            final t = m.getTangentForOffset(d);
            if (t != null) canvas.drawCircle(t.position, related ? 2.2 : 1.6, dot);
          }
        }
      }
      _arrowHead(canvas, pts.last, pts[pts.length - 2], Paint()..color = color.withValues(alpha: dim ? 0.15 : (related ? 0.95 : 0.6)));
      if (e.label.isNotEmpty) {
        final lc = e.label.toLowerCase();
        final labelColor = lc.startsWith('y') || lc == 'true' || lc == 'ok'
            ? const Color(0xFF4ADE80)
            : (lc.startsWith('n') || lc == 'false' ? const Color(0xFFF87171) : Colors.white70);
        _label(canvas, e.label, labelAt, labelColor.withValues(alpha: dim ? 0.3 : 1));
      }
    }

    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final c = _kindColors[n.kind]!;
      final active = hover == i;
      final dim = hover != null && !active && !edges.any((e) => (e.from == hover && e.to == i) || (e.to == hover && e.from == i));
      final shape = _shape(n);
      if (active) {
        canvas.drawPath(shape, Paint()..color = c.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
      }
      canvas.drawPath(shape, Paint()..color = Color.alphaBlend(c.withValues(alpha: active ? 0.24 : 0.14), const Color(0xFF151518)));
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 2 : 1.4
          ..color = c.withValues(alpha: dim ? 0.3 : 0.85),
      );
      if (n.kind == _Kind.subprocess) {
        final r = n.rect;
        final inner = Paint()
          ..color = c.withValues(alpha: dim ? 0.3 : 0.7)
          ..strokeWidth = 1.2;
        canvas.drawLine(Offset(r.left + 10, r.top), Offset(r.left + 10, r.bottom), inner);
        canvas.drawLine(Offset(r.right - 10, r.top), Offset(r.right - 10, r.bottom), inner);
      }
      final tp = TextPainter(
        text: TextSpan(text: n.label, style: _labelStyle.copyWith(color: Colors.white.withValues(alpha: dim ? 0.45 : 1))),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 3,
        ellipsis: '…',
      )..layout(maxWidth: n.kind == _Kind.decision ? 130 : 170);
      tp.paint(canvas, n.center - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_FlowchartPainter old) => true;
}

/// Shared spacing constant for the painter (kept next to the layout code's value).
abstract final class _FlowchartBlockStateGap {
  static const double rowGap = 58;
}

class _WalkControls extends StatelessWidget {
  final int? position;
  final int total;
  final VoidCallback onPrev, onNext, onReset;
  const _WalkControls({required this.position, required this.total, required this.onPrev, required this.onNext, required this.onReset});

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: BorderSide(color: AppColors.borderStrong),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
    );
    final pos = position;
    if (pos == null) {
      return OutlinedButton.icon(
        onPressed: onNext,
        style: style,
        icon: const Icon(Icons.play_arrow_rounded, size: 18),
        label: const Text('Walk through the flow'),
      );
    }
    return Row(
      children: [
        OutlinedButton(onPressed: pos > 0 ? onPrev : null, style: style, child: const Text('Prev step')),
        const SizedBox(width: AppSpace.sm),
        OutlinedButton(onPressed: pos < total - 1 ? onNext : null, style: style, child: const Text('Next step')),
        const Spacer(),
        Text('Step ${pos + 1} of $total', style: AppText.caption.copyWith(color: AppColors.textTertiary)),
        IconButton(
          tooltip: 'Show the whole flow',
          onPressed: onReset,
          icon: Icon(Icons.close_rounded, size: 18, color: AppColors.textTertiary),
        ),
      ],
    );
  }
}

class _StepDetails extends StatelessWidget {
  final int index;
  final _FNode node;
  final Color color;
  const _StepDetails({required this.index, required this.node, required this.color});

  static const _kindNames = {
    _Kind.start: 'Start',
    _Kind.end: 'End',
    _Kind.process: 'Step',
    _Kind.decision: 'Decision',
    _Kind.io: 'Input / output',
    _Kind.subprocess: 'Sub-process',
  };

  @override
  Widget build(BuildContext context) {
    return WidgetPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border: Border.all(color: color.withValues(alpha: 0.5)),
                ),
                child: Text(_kindNames[node.kind]!.toUpperCase(),
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: color)),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text('$index. ${node.label}', style: AppText.body.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (node.note.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(node.note, style: AppText.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.5)),
          ],
          if (node.code.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(color: AppColors.surfaceRaised, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: SelectableText(node.code,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: Colors.white, height: 1.45)),
            ),
          ],
        ],
      ),
    );
  }
}
