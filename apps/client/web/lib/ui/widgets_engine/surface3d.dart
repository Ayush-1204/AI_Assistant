import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:math_expressions/math_expressions.dart' hide Stack;

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// 3D surface z = f(x, y): a shaded height-map mesh (depth-sorted quads, Lambert lighting,
/// colour from minima → zero plane → peak) that turns slowly and can be dragged to rotate.
/// Parameter sliders reshape it live; several expressions become preset chips. Formulas that use
/// `t` animate in real time.
///
/// JSON: {title, subtitle?, expressions:[{label, expr}] | expr, params?:[{name, label?, min, max, value, step?}],
///        x?:{min,max}, y?:{min,max}, resolution?: 16..50}
class Surface3DBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const Surface3DBlock({super.key, required this.data, this.embedded = false});

  @override
  State<Surface3DBlock> createState() => _Surface3DBlockState();
}

class _SParam {
  final String name, label;
  final double min, max, step;
  double value;
  _SParam(this.name, this.label, this.min, this.max, this.step, this.value);
}

class _Surface3DBlockState extends State<Surface3DBlock> with SingleTickerProviderStateMixin {
  final _parser = GrammarParser();
  late final List<(String, Expression)> _exprs;
  late final List<_SParam> _params;
  late final double _x0, _x1, _y0, _y1;
  late final int _n;
  late final bool _animated;
  int _active = 0;
  String? _error;

  // Orbit camera.
  double _yaw = 0.7, _pitch = 0.62;
  bool _dragging = false;
  double _time = 0;
  Duration _last = Duration.zero;
  late final Ticker _ticker;

  List<List<double>>? _z; // cached grid
  double _zMin = 0, _zMax = 0;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    String norm(String s) => s.replaceAll('**', '^').replaceAll('π', 'pi').replaceAll('·', '*');
    final raw = d['expressions'] is List
        ? asMapList(d['expressions'], max: 6)
        : [
            {'label': asText(d['label'], 'z = f(x, y)'), 'expr': asText(d['expr'])},
          ];
    final exprs = <(String, Expression)>[];
    final sources = <String>[];
    try {
      for (final e in raw) {
        final src = norm(asText(e['expr'] ?? e['z']));
        if (src.isEmpty) continue;
        sources.add(src);
        exprs.add((asText(e['label'], src), _parser.parse(src)));
      }
    } catch (e) {
      _error = "Couldn't read the formula: $e";
    }
    _exprs = exprs;
    _params = [
      for (final p in asMapList(d['params'], max: 6))
        () {
          final min = asDouble(p['min']) ?? 0, max = asDouble(p['max']) ?? 1;
          return _SParam(asText(p['name']), asText(p['label'] ?? p['name']), min, max,
              asDouble(p['step']) ?? (max - min) / 100, (asDouble(p['value']) ?? min).clamp(min, max));
        }(),
    ];
    Map<String, dynamic> range(String k) => d[k] is Map ? Map<String, dynamic>.from(d[k]) : const {};
    _x0 = asDouble(range('x')['min']) ?? -3;
    _x1 = asDouble(range('x')['max']) ?? 3;
    _y0 = asDouble(range('y')['min']) ?? _x0;
    _y1 = asDouble(range('y')['max']) ?? _x1;
    _n = (asDouble(d['resolution']) ?? 36).round().clamp(16, 50);
    _animated = sources.any(RegExp(r'\b(t|time)\b').hasMatch);
    _ticker = createTicker(_tick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (!mounted) return;
    setState(() {
      if (!_dragging) _yaw += dt * 0.25; // slow showcase turn
      if (_animated) {
        _time += dt;
        _z = null;
      }
    });
  }

  void _evaluate() {
    if (_z != null || _exprs.isEmpty) return;
    final cm = ContextModel()
      ..bindVariableName('pi', Number(math.pi))
      ..bindVariableName('e', Number(math.e))
      ..bindVariableName('t', Number(_time))
      ..bindVariableName('time', Number(_time));
    for (final p in _params) {
      cm.bindVariableName(p.name, Number(p.value));
    }
    final ev = RealEvaluator(cm);
    final expr = _exprs[_active.clamp(0, _exprs.length - 1)].$2;
    var lo = double.infinity, hi = -double.infinity;
    final grid = List.generate(_n + 1, (i) {
      final x = _x0 + (_x1 - _x0) * i / _n;
      cm.bindVariableName('x', Number(x));
      return List.generate(_n + 1, (j) {
        final y = _y0 + (_y1 - _y0) * j / _n;
        cm.bindVariableName('y', Number(y));
        double z;
        try {
          z = ev.evaluate(expr).toDouble();
        } catch (_) {
          z = 0;
        }
        if (!z.isFinite) z = 0;
        lo = math.min(lo, z);
        hi = math.max(hi, z);
        return z;
      });
    });
    _z = grid;
    _zMin = lo;
    _zMax = hi;
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null || _exprs.isEmpty) {
      return Text(_error ?? 'No surface formula', style: AppText.caption.copyWith(color: AppColors.danger));
    }
    _evaluate();
    final label = _exprs[_active].$1;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WidgetPanel(
          child: Wrap(
            spacing: AppSpace.xxl,
            runSpacing: AppSpace.md,
            children: [
              _stat('Active surface', label),
              _stat('Extrema [min z, max z]', '[${formatNum(_zMin)}, ${formatNum(_zMax)}]', mono: true),
              _stat('Mesh', '${(_n + 1) * (_n + 1)} vertices${_params.isEmpty ? '' : ' · ${_params.map((p) => '${p.name}=${formatNum(p.value)}').join(' · ')}'}',
                  mono: true),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: 340,
            child: Stack(
              children: [
                Positioned.fill(
                  child: MouseRegion(
                    cursor: _dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
                    child: GestureDetector(
                      onPanStart: (_) => setState(() => _dragging = true),
                      onPanUpdate: (d) => setState(() {
                        _yaw -= d.delta.dx * 0.01;
                        _pitch = (_pitch + d.delta.dy * 0.008).clamp(0.12, 1.35);
                      }),
                      onPanEnd: (_) => setState(() => _dragging = false),
                      child: CustomPaint(
                        painter: _SurfacePainter(
                          z: _z!,
                          zMin: _zMin,
                          zMax: _zMax,
                          yaw: _yaw,
                          pitch: _pitch,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: AppSpace.md,
                  right: AppSpace.md,
                  child: _legend(),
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
                    child: Text('${_n + 1}×${_n + 1} height map · drag to rotate',
                        style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_exprs.length > 1 || _params.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          WidgetPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_exprs.length > 1) ...[
                  Text('Surface function z = f(x, y)', style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: AppSpace.sm),
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.sm,
                    children: [
                      for (var k = 0; k < _exprs.length; k++)
                        InkWell(
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          onTap: () => setState(() {
                            _active = k;
                            _z = null;
                          }),
                          child: AnimatedContainer(
                            duration: AppMotion.fast,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: k == _active ? AppColors.accentSoft : Colors.transparent,
                              borderRadius: BorderRadius.circular(AppRadius.pill),
                              border: Border.all(color: k == _active ? AppColors.accent : AppColors.border),
                            ),
                            child: Text(_exprs[k].$1,
                                style: AppText.bodySmall.copyWith(
                                    color: k == _active ? Colors.white : AppColors.textSecondary,
                                    fontWeight: k == _active ? FontWeight.w600 : FontWeight.w500)),
                          ),
                        ),
                    ],
                  ),
                ],
                for (final p in _params)
                  Row(
                    children: [
                      SizedBox(width: 150, child: Text(p.label, style: AppText.bodySmall)),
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
                            min: p.min,
                            max: p.max,
                            value: p.value,
                            onChanged: (v) => setState(() {
                              p.value = v;
                              _z = null;
                            }),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(formatNum(p.value),
                            textAlign: TextAlign.right, style: AppText.bodySmall.copyWith(fontFamily: 'monospace')),
                      ),
                    ],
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

  Widget _stat(String label, String value, {bool mono = false}) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 260),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 15, color: Colors.white, fontWeight: FontWeight.w600, fontFamily: mono ? 'monospace' : null)),
        ],
      ),
    );
  }

  Widget _legend() {
    Widget dot(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(t, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
        ]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
      decoration: BoxDecoration(color: AppColors.surfaceRaised.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Wrap(spacing: AppSpace.md, children: [
        dot(_SurfacePainter.low, 'Minima'),
        dot(_SurfacePainter.mid, 'Zero plane'),
        dot(_SurfacePainter.high, 'Peak'),
      ]),
    );
  }
}

class _SurfacePainter extends CustomPainter {
  final List<List<double>> z;
  final double zMin, zMax, yaw, pitch;
  _SurfacePainter({required this.z, required this.zMin, required this.zMax, required this.yaw, required this.pitch});

  static const low = Color(0xFFC4B5FD);
  static const mid = Color(0xFF8CC8FF);
  static const high = Color(0xFFFCD34D);

  Color _color(double v) {
    // Below zero: minima → zero-plane blue; above: blue → peak amber (zero sits where 0 falls in range).
    if (zMax == zMin) return mid;
    final zero = (zMin < 0 && zMax > 0) ? (0 - zMin) / (zMax - zMin) : 0.5;
    final t = (v - zMin) / (zMax - zMin);
    return t < zero ? Color.lerp(low, mid, zero == 0 ? 1 : t / zero)! : Color.lerp(mid, high, zero == 1 ? 1 : (t - zero) / (1 - zero))!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = z.length - 1;
    if (n < 1) return;
    final range = (zMax - zMin).abs() < 1e-9 ? 1.0 : zMax - zMin;
    final zMid = (zMax + zMin) / 2;
    final cy = math.cos(yaw), sy = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
    // Fit the rotated square's diagonal inside the panel.
    final scale = math.min(size.width * 0.34, size.height * 0.36);
    final center = Offset(size.width / 2, size.height / 2);
    canvas.clipRect(Offset.zero & size);
    const camera = 3.6;

    // World → rotated (x right, d depth, h up) for every vertex.
    final rx = List.generate(n + 1, (_) => List.filled(n + 1, 0.0));
    final rd = List.generate(n + 1, (_) => List.filled(n + 1, 0.0));
    final rh = List.generate(n + 1, (_) => List.filled(n + 1, 0.0));
    final screen = List.generate(n + 1, (_) => List.filled(n + 1, Offset.zero));
    for (var i = 0; i <= n; i++) {
      for (var j = 0; j <= n; j++) {
        final x = -1 + 2 * i / n, y = -1 + 2 * j / n;
        final h = (z[i][j] - zMid) / range * 0.9;
        final x1 = x * cy - y * sy, y1 = x * sy + y * cy;
        final d = y1 * cp - h * sp;
        final up = y1 * sp + h * cp;
        rx[i][j] = x1;
        rd[i][j] = d;
        rh[i][j] = up;
        final f = camera / (camera + d);
        screen[i][j] = center + Offset(x1 * scale * f, -up * scale * f);
      }
    }

    // Quads far → near.
    final quads = <(double, int, int)>[];
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        quads.add(((rd[i][j] + rd[i + 1][j] + rd[i][j + 1] + rd[i + 1][j + 1]) / 4, i, j));
      }
    }
    quads.sort((a, b) => b.$1.compareTo(a.$1));

    const light = (0.35, -0.55, 0.76); // (x, depth, up), normalised enough
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5
      ..color = Colors.white.withValues(alpha: 0.18);
    for (final (_, i, j) in quads) {
      // Normal from the two diagonals in rotated space.
      final ax = rx[i + 1][j + 1] - rx[i][j], ad = rd[i + 1][j + 1] - rd[i][j], ah = rh[i + 1][j + 1] - rh[i][j];
      final bx = rx[i][j + 1] - rx[i + 1][j], bd = rd[i][j + 1] - rd[i + 1][j], bh = rh[i][j + 1] - rh[i + 1][j];
      var nx = ad * bh - ah * bd, nd = ah * bx - ax * bh, nh = ax * bd - ad * bx;
      final len = math.sqrt(nx * nx + nd * nd + nh * nh);
      if (len > 0) {
        nx /= len;
        nd /= len;
        nh /= len;
      }
      final lambert = (nx * light.$1 + nd * light.$2 + nh * light.$3).abs();
      final avgZ = (z[i][j] + z[i + 1][j] + z[i][j + 1] + z[i + 1][j + 1]) / 4;
      final base = _color(avgZ);
      final shade = 0.55 + 0.45 * lambert;
      final color = Color.fromARGB(
        255,
        (base.r * 255 * shade).round().clamp(0, 255),
        (base.g * 255 * shade).round().clamp(0, 255),
        (base.b * 255 * shade).round().clamp(0, 255),
      );
      final path = Path()
        ..moveTo(screen[i][j].dx, screen[i][j].dy)
        ..lineTo(screen[i + 1][j].dx, screen[i + 1][j].dy)
        ..lineTo(screen[i + 1][j + 1].dx, screen[i + 1][j + 1].dy)
        ..lineTo(screen[i][j + 1].dx, screen[i][j + 1].dy)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(path, wire);
    }
  }

  @override
  bool shouldRepaint(_SurfacePainter old) => true;
}
