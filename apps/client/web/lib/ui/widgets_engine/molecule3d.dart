import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'widget_tokens.dart';
import 'widget_frame.dart';

/// 3D ball-and-stick molecule / crystal viewer: rotates on its own, drag to turn, tap an atom for
/// details. Built-in presets give exact geometry (so the model never has to invent coordinates);
/// custom structures can be sent as atoms (Å) with optional bonds (otherwise inferred by distance).
///
/// JSON: {title, subtitle?, preset?: water|methane|ammonia|co2|benzene|ethanol|nacl|diamond|silicon,
///        presets?: [names] (switch chips), atoms?:[{element, x, y, z, label?}], bonds?:[[i, j, order?]]}
class Molecule3DBlock extends StatefulWidget {
  final Map<String, dynamic> data;
  final bool embedded;
  const Molecule3DBlock({super.key, required this.data, this.embedded = false});

  @override
  State<Molecule3DBlock> createState() => _Molecule3DBlockState();
}

class _Atom {
  final String element, label;
  final double x, y, z;
  _Atom(this.element, this.label, this.x, this.y, this.z);
}

class _Bond {
  final int a, b, order;
  _Bond(this.a, this.b, this.order);
}

class _Structure {
  final String name;
  final List<_Atom> atoms;
  final List<_Bond> bonds;
  final String note;
  _Structure(this.name, this.atoms, this.bonds, this.note);
}

// Element colour, covalent radius (Å), full name.
const _elements = <String, (Color, double, String)>{
  'H': (Color(0xFF8FD3FF), 0.31, 'Hydrogen'),
  'C': (Color(0xFF8B93C9), 0.76, 'Carbon'),
  'N': (Color(0xFF4F7CFF), 0.71, 'Nitrogen'),
  'O': (Color(0xFFFF6B6B), 0.66, 'Oxygen'),
  'F': (Color(0xFF7CF5A4), 0.57, 'Fluorine'),
  'Na': (Color(0xFFB39DFF), 1.66, 'Sodium'),
  'Cl': (Color(0xFF4ADE80), 1.02, 'Chlorine'),
  'Si': (Color(0xFFFBBF24), 1.11, 'Silicon'),
  'P': (Color(0xFFFB923C), 1.07, 'Phosphorus'),
  'S': (Color(0xFFFDE047), 1.05, 'Sulfur'),
  'Fe': (Color(0xFFE08A5B), 1.32, 'Iron'),
  'Cu': (Color(0xFFE0A15B), 1.32, 'Copper'),
  'Au': (Color(0xFFFFD166), 1.36, 'Gold'),
  'Ca': (Color(0xFF9AE6B4), 1.76, 'Calcium'),
  'K': (Color(0xFFC4B5FD), 2.03, 'Potassium'),
  'Mg': (Color(0xFF86EFAC), 1.41, 'Magnesium'),
  'Br': (Color(0xFFB45309), 1.20, 'Bromine'),
  'I': (Color(0xFF9333EA), 1.39, 'Iodine'),
};

(Color, double, String) _el(String e) => _elements[e] ?? (const Color(0xFFCBD5E1), 0.9, e);

_Structure? _preset(String name) {
  final n = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  List<_Atom> a(List<(String, double, double, double)> xs) =>
      [for (var i = 0; i < xs.length; i++) _Atom(xs[i].$1, '${xs[i].$1}${i + 1}', xs[i].$2, xs[i].$3, xs[i].$4)];
  switch (n) {
    case 'water':
    case 'h2o':
      return _Structure('Water (H₂O)', a([('O', 0, 0, 0), ('H', 0.757, 0.586, 0), ('H', -0.757, 0.586, 0)]),
          [_Bond(0, 1, 1), _Bond(0, 2, 1)], 'Bent · H–O–H 104.5° · O–H 0.96 Å');
    case 'methane':
    case 'ch4':
      const d = 0.629;
      return _Structure('Methane (CH₄)', a([('C', 0, 0, 0), ('H', d, d, d), ('H', -d, -d, d), ('H', -d, d, -d), ('H', d, -d, -d)]),
          [for (var i = 1; i <= 4; i++) _Bond(0, i, 1)], 'Tetrahedral · 109.5° · C–H 1.09 Å');
    case 'ammonia':
    case 'nh3':
      return _Structure('Ammonia (NH₃)',
          a([('N', 0, 0, 0.12), ('H', 0.94, 0, -0.27), ('H', -0.47, 0.814, -0.27), ('H', -0.47, -0.814, -0.27)]),
          [for (var i = 1; i <= 3; i++) _Bond(0, i, 1)], 'Trigonal pyramidal · 107° · N–H 1.01 Å');
    case 'co2':
    case 'carbondioxide':
      return _Structure('Carbon dioxide (CO₂)', a([('C', 0, 0, 0), ('O', 1.16, 0, 0), ('O', -1.16, 0, 0)]),
          [_Bond(0, 1, 2), _Bond(0, 2, 2)], 'Linear · 180° · C=O 1.16 Å');
    case 'benzene':
    case 'c6h6':
      final atoms = <(String, double, double, double)>[];
      for (var i = 0; i < 6; i++) {
        final t = i * math.pi / 3;
        atoms.add(('C', 1.39 * math.cos(t), 1.39 * math.sin(t), 0));
      }
      for (var i = 0; i < 6; i++) {
        final t = i * math.pi / 3;
        atoms.add(('H', 2.48 * math.cos(t), 2.48 * math.sin(t), 0));
      }
      return _Structure('Benzene ring (C₆H₆)', a(atoms), [
        for (var i = 0; i < 6; i++) _Bond(i, (i + 1) % 6, i.isEven ? 2 : 1),
        for (var i = 0; i < 6; i++) _Bond(i, i + 6, 1),
      ], 'Planar aromatic ring · C–C 1.39 Å · C–H 1.09 Å');
    case 'ethanol':
    case 'c2h5oh':
      return _Structure('Ethanol (C₂H₅OH)', a([
        ('C', -0.75, -0.2, 0), ('C', 0.75, 0.25, 0), ('O', 1.55, -0.9, 0), ('H', 2.45, -0.6, 0),
        ('H', -1.3, 0.75, 0), ('H', -1.0, -0.8, 0.88), ('H', -1.0, -0.8, -0.88), ('H', 0.95, 0.88, 0.88), ('H', 0.95, 0.88, -0.88),
      ]), [
        _Bond(0, 1, 1), _Bond(1, 2, 1), _Bond(2, 3, 1), _Bond(0, 4, 1), _Bond(0, 5, 1), _Bond(0, 6, 1), _Bond(1, 7, 1), _Bond(1, 8, 1),
      ], 'C–C 1.53 Å · C–O 1.43 Å · O–H 0.97 Å');
    case 'nacl':
    case 'sodiumchloride':
    case 'rocksalt':
      final atoms = <(String, double, double, double)>[];
      const s = 2.82;
      for (var i = -1; i <= 1; i++) {
        for (var j = -1; j <= 1; j++) {
          for (var k = -1; k <= 1; k++) {
            atoms.add(((i + j + k).isEven ? 'Na' : 'Cl', i * s, j * s, k * s));
          }
        }
      }
      return _Structure('NaCl rock salt', a(atoms), _bondsByDistance(a(atoms), maxDist: s * 1.05),
          'Face-centred cubic · Na–Cl 2.82 Å · 6-fold coordination');
    case 'diamond':
    case 'silicon':
    case 'si':
      final element = n == 'diamond' ? 'C' : 'Si';
      final lat = n == 'diamond' ? 3.57 : 5.43;
      final frac = <(double, double, double)>[
        (0, 0, 0), (0, .5, .5), (.5, 0, .5), (.5, .5, 0),
        (.25, .25, .25), (.25, .75, .75), (.75, .25, .75), (.75, .75, .25),
        (1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 0), (1, 0, 1), (0, 1, 1), (1, 1, 1), (1, .5, .5), (.5, 1, .5), (.5, .5, 1),
      ];
      final atoms = [for (final f in frac) (element, (f.$1 - .5) * lat, (f.$2 - .5) * lat, (f.$3 - .5) * lat)];
      return _Structure(n == 'diamond' ? 'Diamond cubic (C)' : 'Si diamond cubic', a(atoms),
          _bondsByDistance(a(atoms), maxDist: lat * math.sqrt(3) / 4 * 1.05),
          'Tetrahedral network · ${element == 'C' ? 'C–C 1.54' : 'Si–Si 2.35'} Å');
  }
  return null;
}

List<_Bond> _bondsByDistance(List<_Atom> atoms, {double? maxDist}) {
  final bonds = <_Bond>[];
  for (var i = 0; i < atoms.length; i++) {
    for (var j = i + 1; j < atoms.length; j++) {
      final d = math.sqrt(math.pow(atoms[i].x - atoms[j].x, 2) + math.pow(atoms[i].y - atoms[j].y, 2) + math.pow(atoms[i].z - atoms[j].z, 2));
      final limit = maxDist ?? (_el(atoms[i].element).$2 + _el(atoms[j].element).$2) * 1.2;
      if (d > 0.4 && d <= limit) bonds.add(_Bond(i, j, 1));
    }
  }
  return bonds;
}

String _formula(List<_Atom> atoms) {
  const sub = {'0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', '7': '₇', '8': '₈', '9': '₉'};
  final counts = <String, int>{};
  for (final a in atoms) {
    counts[a.element] = (counts[a.element] ?? 0) + 1;
  }
  final order = [
    if (counts.containsKey('C')) 'C',
    if (counts.containsKey('C') && counts.containsKey('H')) 'H',
    ...(counts.keys.where((e) => !(counts.containsKey('C') && (e == 'C' || e == 'H'))).toList()..sort()),
  ];
  return order.map((e) => counts[e]! == 1 ? e : '$e${counts[e]!.toString().split('').map((d) => sub[d]).join()}').join();
}

class _Molecule3DBlockState extends State<Molecule3DBlock> with SingleTickerProviderStateMixin {
  late final List<_Structure> _structures;
  int _active = 0;
  int? _selected;
  double _yaw = 0.4, _pitch = 0.35;
  double _spin = 0.5; // rotation speed multiplier
  double _ballScale = 1.0;
  bool _dragging = false;
  Duration _last = Duration.zero;
  late final Ticker _ticker;
  List<Offset> _screen = const [];
  List<double> _radii = const [];

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    final list = <_Structure>[];
    final custom = asMapList(d['atoms'], max: 120);
    if (custom.isNotEmpty) {
      final atoms = <_Atom>[];
      for (var i = 0; i < custom.length; i++) {
        final m = custom[i];
        final el = asText(m['element'] ?? m['el'], 'C');
        atoms.add(_Atom(el, asText(m['label'], '$el${i + 1}'), asDouble(m['x']) ?? 0, asDouble(m['y']) ?? 0, asDouble(m['z']) ?? 0));
      }
      final rawBonds = d['bonds'] is List ? d['bonds'] as List : const [];
      final bonds = <_Bond>[
        for (final b in rawBonds)
          if (b is List && b.length >= 2 && b[0] is num && b[1] is num && (b[0] as num) < atoms.length && (b[1] as num) < atoms.length)
            _Bond((b[0] as num).toInt(), (b[1] as num).toInt(), b.length > 2 && b[2] is num ? (b[2] as num).toInt() : 1),
      ];
      list.add(_Structure(asText(d['name'] ?? d['title'], 'Structure'), atoms, bonds.isEmpty ? _bondsByDistance(atoms) : bonds,
          asText(d['note'])));
    }
    final names = [
      if (d['preset'] != null) asText(d['preset']),
      for (final p in (d['presets'] is List ? d['presets'] as List : const [])) p.toString(),
    ];
    for (final name in names) {
      final s = _preset(name);
      if (s != null && !list.any((x) => x.name == s.name)) list.add(s);
    }
    _structures = list;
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
    if (!mounted || _dragging) return;
    setState(() => _yaw += dt * 0.6 * _spin);
  }

  @override
  Widget build(BuildContext context) {
    if (_structures.isEmpty) {
      return Text('No structure to draw', style: AppText.caption.copyWith(color: AppColors.textTertiary));
    }
    final s = _structures[_active.clamp(0, _structures.length - 1)];
    final elementCounts = <String, int>{};
    for (final a in s.atoms) {
      elementCounts[a.element] = (elementCounts[a.element] ?? 0) + 1;
    }
    final sel = _selected;
    String? selInfo;
    if (sel != null && sel < s.atoms.length) {
      final atom = s.atoms[sel];
      final neighbours = [
        for (final b in s.bonds)
          if (b.a == sel || b.b == sel) s.atoms[b.a == sel ? b.b : b.a],
      ];
      String dist(_Atom o) =>
          math.sqrt(math.pow(atom.x - o.x, 2) + math.pow(atom.y - o.y, 2) + math.pow(atom.z - o.z, 2)).toStringAsFixed(2);
      selInfo = 'Selected ${_el(atom.element).$3} ${atom.label} · radius ${_el(atom.element).$2} Å'
          '${neighbours.isEmpty ? '' : ' · bonded to ${neighbours.take(4).map((o) => '${o.label} (${dist(o)} Å)').join(', ')}'}';
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WidgetPanel(
          child: Wrap(
            spacing: AppSpace.xxl,
            runSpacing: AppSpace.md,
            children: [
              _stat('Structure', s.name),
              _stat('Composition', '${_formula(s.atoms)} · ${s.atoms.length} atoms · ${s.bonds.length} bonds', mono: true),
              if (s.note.isNotEmpty) _stat('Geometry', s.note, mono: true),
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
                        _pitch = (_pitch + d.delta.dy * 0.01).clamp(-1.4, 1.4);
                      }),
                      onPanEnd: (_) => setState(() => _dragging = false),
                      onTapUp: (d) {
                        int? hit;
                        var best = double.infinity;
                        for (var i = 0; i < _screen.length; i++) {
                          final dd = (_screen[i] - d.localPosition).distance;
                          if (dd <= _radii[i] + 4 && dd < best) {
                            best = dd;
                            hit = i;
                          }
                        }
                        setState(() => _selected = hit);
                      },
                      child: CustomPaint(
                        painter: _MoleculePainter(
                          structure: s,
                          yaw: _yaw,
                          pitch: _pitch,
                          ballScale: _ballScale,
                          selected: sel,
                          onProjected: (screen, radii) {
                            _screen = screen;
                            _radii = radii;
                          },
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: AppSpace.md,
                  right: AppSpace.md,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
                    decoration: BoxDecoration(
                        color: AppColors.surfaceRaised.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(AppRadius.pill)),
                    child: Wrap(
                      spacing: AppSpace.md,
                      children: [
                        for (final e in elementCounts.entries)
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 9, height: 9, decoration: BoxDecoration(color: _el(e.key).$1, shape: BoxShape.circle)),
                            const SizedBox(width: 5),
                            Text('${_el(e.key).$3} (${e.value})', style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                          ]),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: AppSpace.md,
                  bottom: AppSpace.md,
                  right: AppSpace.md,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: 6),
                      decoration: BoxDecoration(
                          color: AppColors.surfaceRaised.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(AppRadius.pill)),
                      child: Text(selInfo ?? 'Drag to rotate · tap an atom for details',
                          style: AppText.caption.copyWith(color: AppColors.textSecondary)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        WidgetPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_structures.length > 1) ...[
                Text('Structure preset', style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    for (var k = 0; k < _structures.length; k++)
                      InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        onTap: () => setState(() {
                          _active = k;
                          _selected = null;
                        }),
                        child: AnimatedContainer(
                          duration: AppMotion.fast,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: k == _active ? AppColors.accentSoft : Colors.transparent,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            border: Border.all(color: k == _active ? AppColors.accent : AppColors.border),
                          ),
                          child: Text('${_structures[k].name} (${_structures[k].atoms.length})',
                              style: AppText.bodySmall.copyWith(
                                  color: k == _active ? Colors.white : AppColors.textSecondary,
                                  fontWeight: k == _active ? FontWeight.w600 : FontWeight.w500)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              _slider('Rotation speed', _spin, 0, 2, (v) => _spin = v, '${_spin.toStringAsFixed(1)}×'),
              _slider('Atom size', _ballScale, 0.5, 1.6, (v) => _ballScale = v, _ballScale.toStringAsFixed(1)),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) return content;
    return WidgetFrame(title: widget.data['title']?.toString(), subtitle: widget.data['subtitle']?.toString(), child: content);
  }

  Widget _stat(String label, String value, {bool mono = false}) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 140, maxWidth: 280),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.caption.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14.5, color: Colors.white, fontWeight: FontWeight.w600, fontFamily: mono ? 'monospace' : null)),
        ],
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> set, String text) {
    return Row(
      children: [
        SizedBox(width: 130, child: Text(label, style: AppText.bodySmall)),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
              thumbColor: Colors.white,
              overlayColor: AppColors.accent.withValues(alpha: 0.2),
              trackHeight: 3,
            ),
            child: Slider(min: min, max: max, value: value.clamp(min, max), onChanged: (v) => setState(() => set(v))),
          ),
        ),
        SizedBox(width: 48, child: Text(text, textAlign: TextAlign.right, style: AppText.bodySmall.copyWith(fontFamily: 'monospace'))),
      ],
    );
  }
}

class _MoleculePainter extends CustomPainter {
  final _Structure structure;
  final double yaw, pitch, ballScale;
  final int? selected;
  final void Function(List<Offset>, List<double>) onProjected;

  _MoleculePainter({
    required this.structure,
    required this.yaw,
    required this.pitch,
    required this.ballScale,
    required this.selected,
    required this.onProjected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final atoms = structure.atoms;
    if (atoms.isEmpty) return;
    // Centre and fit.
    var cx = 0.0, cy = 0.0, cz = 0.0;
    for (final a in atoms) {
      cx += a.x;
      cy += a.y;
      cz += a.z;
    }
    cx /= atoms.length;
    cy /= atoms.length;
    cz /= atoms.length;
    var extent = 1.0;
    for (final a in atoms) {
      extent = math.max(extent, math.sqrt(math.pow(a.x - cx, 2) + math.pow(a.y - cy, 2) + math.pow(a.z - cz, 2)));
    }
    final scale = math.min(size.width, size.height) * 0.38 / extent;
    final center = size.center(Offset.zero);
    final cyw = math.cos(yaw), syw = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
    final camera = extent * 4.5;

    final screen = <Offset>[];
    final depth = <double>[];
    final radii = <double>[];
    for (final a in atoms) {
      final x = a.x - cx, y = a.y - cy, z = a.z - cz;
      final x1 = x * cyw + z * syw, z1 = -x * syw + z * cyw;
      final y2 = y * cp - z1 * sp, z2 = y * sp + z1 * cp;
      final f = camera / (camera + z2);
      screen.add(center + Offset(x1 * scale * f, y2 * scale * f));
      depth.add(z2);
      final r = _el(a.element).$2;
      radii.add(math.max(5, (0.22 + r * 0.28) * scale * f * ballScale));
    }
    onProjected(screen, radii);

    // Painter's algorithm over bonds (at their midpoint) and atoms.
    final items = <(double, bool, int)>[
      for (var i = 0; i < structure.bonds.length; i++)
        ((depth[structure.bonds[i].a] + depth[structure.bonds[i].b]) / 2 + 0.01, true, i),
      for (var i = 0; i < atoms.length; i++) (depth[i], false, i),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    for (final (_, isBond, i) in items) {
      if (isBond) {
        final b = structure.bonds[i];
        final p = screen[b.a], q = screen[b.b];
        final dir = q - p;
        final len = dir.distance;
        if (len < 1) continue;
        final normal = Offset(-dir.dy, dir.dx) / len;
        final width = math.max(2.5, scale * 0.09);
        final offsets = b.order >= 2 ? [-width * 0.75, width * 0.75] : [0.0];
        for (final o in offsets) {
          final a0 = p + normal * o, b0 = q + normal * o;
          canvas.drawLine(a0, b0, Paint()
            ..color = const Color(0xFF5A6072)
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round);
          canvas.drawLine(a0 - normal * (width * 0.2), b0 - normal * (width * 0.2), Paint()
            ..color = Colors.white.withValues(alpha: 0.35)
            ..strokeWidth = width * 0.3
            ..strokeCap = StrokeCap.round);
        }
      } else {
        final c = _el(atoms[i].element).$1;
        final r = radii[i];
        final p = screen[i];
        canvas.drawCircle(
          p,
          r,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.35, -0.4),
              radius: 1.0,
              colors: [Color.lerp(c, Colors.white, 0.55)!, c, Color.lerp(c, Colors.black, 0.45)!],
              stops: const [0.0, 0.45, 1.0],
            ).createShader(Rect.fromCircle(center: p, radius: r)),
        );
        if (selected == i) {
          canvas.drawCircle(p, r + 4, Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.white);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_MoleculePainter old) => true;
}
