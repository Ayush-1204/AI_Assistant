import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// Force-directed network: nodes repel each other (Coulomb), edges act as springs (Hooke) and a
/// weak pull keeps the graph centred. Drag any node — on release it springs back and the rest of
/// the graph wobbles into place. Tap a node to highlight its connections.
///
/// JSON: {title, subtitle?, groups?:[{id, label, color?}], nodes:[{id, label, group?, size?}],
///        edges:[{source, target, weight?}], physics?:{repulsion?, spring_length?}, controls?: bool}
class NetworkGraphBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const NetworkGraphBlock({super.key, required this.data, this.embedded = false});

  @override
  State<NetworkGraphBlock> createState() => _NetworkGraphBlockState();
}

class _Node {
  final String id, label;
  final int group;
  final double radius;
  Offset p = Offset.zero;
  Offset v = Offset.zero;
  _Node(this.id, this.label, this.group, this.radius);
}

class _Edge {
  final int a, b;
  final double weight;
  const _Edge(this.a, this.b, this.weight);
}

class _NetworkGraphBlockState extends State<NetworkGraphBlock> with SingleTickerProviderStateMixin {
  static const double _height = 380;
  static const double _springK = 0.035;
  static const double _gravity = 0.003;
  static const double _repulsionScale = 3; // so the slider's 2200 spreads nodes to about the spring length
  static const double _damping = 0.88; // < 1: bouncy but settles

  late final List<_Node> _nodes;
  late final List<_Edge> _edges;
  late final List<(String, Color)> _groups;
  late final List<int> _degree;
  late double _repulsion;
  late double _springLength;
  late final bool _controls;
  late final Ticker _ticker;

  Size _canvas = Size.zero;
  bool _laidOut = false;
  int? _dragging;
  int? _selected;
  final _rng = math.Random(7);

  @override
  void initState() {
    super.initState();
    final d = widget.data;

    // Groups: explicit list first, then any group ids only mentioned on nodes.
    final groupIds = <String>[];
    final groupLabels = <String, String>{};
    final groupColors = <String, String?>{};
    for (final g in asMapList(d['groups'], max: 12)) {
      final id = asText(g['id'] ?? g['label']);
      if (id.isEmpty || groupIds.contains(id)) continue;
      groupIds.add(id);
      groupLabels[id] = asText(g['label'], id);
      groupColors[id] = g['color']?.toString();
    }
    final rawNodes = asMapList(d['nodes'], max: 60);
    for (final n in rawNodes) {
      final g = asText(n['group']);
      if (g.isNotEmpty && !groupIds.contains(g)) {
        groupIds.add(g);
        groupLabels[g] = g;
      }
    }
    _groups = [
      for (var i = 0; i < groupIds.length; i++) (groupLabels[groupIds[i]]!, seriesColor(i, groupColors[groupIds[i]])),
    ];

    final index = <String, int>{};
    final nodes = <_Node>[];
    for (final n in rawNodes) {
      final id = asText(n['id'] ?? n['label']);
      if (id.isEmpty || index.containsKey(id)) continue;
      index[id] = nodes.length;
      final g = groupIds.indexOf(asText(n['group']));
      nodes.add(_Node(id, asText(n['label'], id), g < 0 ? 0 : g, asDouble(n['size']) ?? -1));
    }
    _nodes = nodes;

    _edges = [
      for (final e in asMapList(d['edges'], max: 150))
        if (index[asText(e['source'])] != null && index[asText(e['target'])] != null && e['source'] != e['target'])
          _Edge(index[asText(e['source'])]!, index[asText(e['target'])]!, (asDouble(e['weight']) ?? 1).clamp(0.5, 4)),
    ];
    _degree = List.filled(_nodes.length, 0);
    for (final e in _edges) {
      _degree[e.a]++;
      _degree[e.b]++;
    }
    // Hubs are drawn bigger unless the JSON sets a size.
    for (var i = 0; i < _nodes.length; i++) {
      if (_nodes[i].radius < 0) {
        _nodes[i] = _Node(_nodes[i].id, _nodes[i].label, _nodes[i].group, 10 + math.min(_degree[i], 8) * 1.6);
      }
    }

    final physics = d['physics'] is Map ? Map<String, dynamic>.from(d['physics']) : const <String, dynamic>{};
    _repulsion = (asDouble(physics['repulsion']) ?? 2200).clamp(200, 6000);
    _springLength = (asDouble(physics['spring_length']) ?? 95).clamp(30, 200);
    _controls = d['controls'] is bool ? d['controls'] as bool : true;

    _ticker = createTicker((_) => _tick());
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _wake() {
    if (!_ticker.isActive) _ticker.start();
  }

  void _layoutInitial(Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.32;
    final groups = math.max(_groups.length, 1);
    for (var i = 0; i < _nodes.length; i++) {
      // Start each group in its own sector so clusters form quickly.
      final sector = 2 * math.pi * _nodes[i].group / groups;
      final a = sector + _rng.nextDouble() * (2 * math.pi / groups);
      final rr = r * (0.4 + 0.6 * _rng.nextDouble());
      _nodes[i].p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      _nodes[i].v = Offset.zero;
    }
    // Pre-settle so the first frame is already a readable layout, then let it breathe in.
    for (var s = 0; s < 220; s++) {
      _step(size);
    }
    _laidOut = true;
    _wake();
  }

  /// One physics step. Returns the total kinetic energy (used to sleep when settled).
  double _step(Size size) {
    final n = _nodes.length;
    if (n == 0) return 0;
    final forces = List<Offset>.filled(n, Offset.zero);
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        var d = _nodes[i].p - _nodes[j].p;
        var dist2 = d.distanceSquared;
        if (dist2 < 1) {
          d = Offset(_rng.nextDouble() - 0.5, _rng.nextDouble() - 0.5);
          dist2 = 1;
        }
        final dist = math.sqrt(dist2);
        final f = _repulsion * _repulsionScale / math.max(dist2, 100);
        final fv = d / dist * f;
        forces[i] += fv;
        forces[j] -= fv;
      }
    }
    for (final e in _edges) {
      final d = _nodes[e.b].p - _nodes[e.a].p;
      final dist = math.max(d.distance, 0.01);
      final f = _springK * (dist - _springLength) * (0.6 + 0.4 * e.weight);
      final fv = d / dist * f;
      forces[e.a] += fv;
      forces[e.b] -= fv;
    }
    final center = size.center(Offset.zero);
    var energy = 0.0;
    const margin = 24.0;
    for (var i = 0; i < n; i++) {
      final node = _nodes[i];
      if (i == _dragging) {
        node.v = Offset.zero;
        continue;
      }
      // The canvas is wide and short: pull harder vertically so the graph spreads sideways.
      final toCenter = center - node.p;
      forces[i] += Offset(toCenter.dx * _gravity, toCenter.dy * _gravity * 3);
      var v = (node.v + forces[i]) * _damping;
      if (v.distance > 30) v = v / v.distance * 30;
      node.v = v;
      // Leave room for the legend (top) and the caption strip + labels (bottom).
      node.p = Offset(
        (node.p.dx + v.dx).clamp(margin, math.max(margin, size.width - margin)),
        (node.p.dy + v.dy).clamp(margin + 12, math.max(margin + 12, size.height - 64)),
      );
      energy += v.distanceSquared;
    }
    return energy;
  }

  void _tick() {
    if (!mounted || _canvas == Size.zero) return;
    var energy = 0.0;
    for (var s = 0; s < 2; s++) {
      energy = _step(_canvas);
    }
    setState(() {});
    // Sleep once everything is still and nothing is being dragged.
    if (_dragging == null && energy < 0.02 * _nodes.length) _ticker.stop();
  }

  int? _hit(Offset pos) {
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < _nodes.length; i++) {
      final d = (_nodes[i].p - pos).distance;
      if (d <= _nodes[i].radius + 10 && d < bestD) {
        best = i;
        bestD = d;
      }
    }
    return best;
  }

  void _perturb() {
    for (final node in _nodes) {
      node.v += Offset((_rng.nextDouble() - 0.5) * 40, (_rng.nextDouble() - 0.5) * 40);
    }
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    if (_nodes.isEmpty) {
      return Text('No nodes to draw', style: AppText.caption.copyWith(color: AppColors.textTertiary));
    }
    final selected = _selected;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WidgetPanel(
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(builder: (context, constraints) {
              final size = Size(constraints.maxWidth, _height);
              if (size != _canvas) {
                final old = _canvas;
                _canvas = size;
                if (!_laidOut) {
                  _layoutInitial(size);
                } else if (old != Size.zero) {
                  // Keep the graph centred when the chat column resizes.
                  final shift = size.center(Offset.zero) - old.center(Offset.zero);
                  for (final node in _nodes) {
                    node.p += shift;
                  }
                  _wake();
                }
              }
              return Stack(
                children: [
                  Positioned.fill(
                    child: MouseRegion(
                      cursor: _dragging != null ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => setState(() => _selected = _hit(d.localPosition)),
                        onPanStart: (d) {
                          final i = _hit(d.localPosition);
                          if (i == null) return;
                          setState(() {
                            _dragging = i;
                            _selected = i;
                          });
                          _wake();
                        },
                        onPanUpdate: (d) {
                          final i = _dragging;
                          if (i == null) return;
                          _nodes[i].p = Offset(
                            d.localPosition.dx.clamp(12, size.width - 12),
                            d.localPosition.dy.clamp(12, size.height - 12),
                          );
                          _wake();
                        },
                        onPanEnd: (_) {
                          // Let go: springs pull it back and the graph bounces into place.
                          setState(() => _dragging = null);
                          _wake();
                        },
                        child: CustomPaint(
                          painter: _NetworkPainter(
                            nodes: _nodes,
                            edges: _edges,
                            groups: _groups,
                            selected: selected,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_groups.length > 1)
                    Positioned(
                      top: AppSpace.md,
                      right: AppSpace.md,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceRaised.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Wrap(
                          spacing: AppSpace.md,
                          children: [
                            for (final (label, color) in _groups)
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                                const SizedBox(width: 5),
                                Text(label, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                              ]),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    left: AppSpace.md,
                    bottom: AppSpace.md,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceRaised.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        selected == null
                            ? '${_nodes.length} nodes · ${_edges.length} edges · drag a node to see it spring back'
                            : 'Selected: ${_nodes[selected].label}'
                                '${_groups.length > 1 ? ' (${_groups[_nodes[selected].group].$1})' : ''}'
                                ' · ${_degree[selected]} connection${_degree[selected] == 1 ? '' : 's'}',
                        style: AppText.caption.copyWith(color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ),
        if (_controls) ...[
          const SizedBox(height: AppSpace.md),
          WidgetPanel(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.sm, AppSpace.lg, AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _slider('Repulsion', _repulsion, 200, 6000, (v) => _repulsion = v, (v) => v.round().toString()),
                _slider('Spring length', _springLength, 30, 200, (v) => _springLength = v, (v) => '${v.round()} px'),
                const SizedBox(height: AppSpace.xs),
                OutlinedButton.icon(
                  onPressed: _perturb,
                  icon: const Icon(Icons.bolt_rounded, size: 16),
                  label: const Text('Perturb'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: AppColors.borderStrong),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> set, String Function(double) fmt) {
    return Row(
      children: [
        SizedBox(width: 120, child: Text(label, style: AppText.bodySmall)),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
              thumbColor: Colors.white,
              overlayColor: AppColors.accent.withValues(alpha: 0.2),
              trackHeight: 3,
            ),
            child: Slider(
              min: min,
              max: max,
              value: value.clamp(min, max),
              onChanged: (v) {
                setState(() => set(v));
                _wake();
              },
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(fmt(value), textAlign: TextAlign.right, style: AppText.bodySmall.copyWith(fontFamily: 'monospace')),
        ),
      ],
    );
  }
}

class _NetworkPainter extends CustomPainter {
  final List<_Node> nodes;
  final List<_Edge> edges;
  final List<(String, Color)> groups;
  final int? selected;

  _NetworkPainter({required this.nodes, required this.edges, required this.groups, required this.selected});

  Color _color(int group) => groups.isEmpty ? kSeriesPalette.first : groups[group.clamp(0, groups.length - 1)].$2;

  @override
  void paint(Canvas canvas, Size size) {
    for (final e in edges) {
      final related = selected != null && (e.a == selected || e.b == selected);
      final sameGroup = nodes[e.a].group == nodes[e.b].group;
      final color = related
          ? Colors.white.withValues(alpha: 0.85)
          : sameGroup
              ? _color(nodes[e.a].group).withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.16);
      canvas.drawLine(
        nodes[e.a].p,
        nodes[e.b].p,
        Paint()
          ..color = color
          ..strokeWidth = (related ? 1.5 : 1) * e.weight.clamp(1, 4)
          ..strokeCap = StrokeCap.round,
      );
    }
    for (var i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final c = _color(n.group);
      canvas.drawCircle(n.p, n.radius + 4, Paint()..color = c.withValues(alpha: 0.12));
      canvas.drawCircle(n.p, n.radius, Paint()..color = c);
      if (i == selected) {
        canvas.drawCircle(
          n.p,
          n.radius + 3,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
      final tp = TextPainter(
        text: TextSpan(
          text: n.label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            shadows: [Shadow(color: Colors.black, blurRadius: 4)],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 140);
      tp.paint(canvas, n.p + Offset(-tp.width / 2, n.radius + 4));
    }
  }

  @override
  bool shouldRepaint(_NetworkPainter old) => true;
}
