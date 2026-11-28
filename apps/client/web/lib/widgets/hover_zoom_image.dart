import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class HoverZoomImage extends StatefulWidget {
  final Widget child;
  final double scale;
  final Duration duration;
  final BorderRadiusGeometry? borderRadius;

  const HoverZoomImage({
    super.key,
    required this.child,
    this.scale = 1.05,
    this.duration = const Duration(seconds: 10),
    this.borderRadius,
  });

  @override
  State<HoverZoomImage> createState() => _HoverZoomImageState();
}

class _HoverZoomImageState extends State<HoverZoomImage> {
  bool _isHovered = false;

  // Two-finger "peek": a trackpad pinch over the image zooms it toward the cursor
  // (the browser delivers the pinch as Ctrl+wheel, which Flutter turns into a PointerScaleEvent).
  // It eases back when the pointer leaves.
  double _peek = 1.0;
  Alignment _peekOrigin = Alignment.center;
  bool _pinching = false;

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScaleEvent) return;
    // Claim the event so the browser doesn't zoom the whole page instead.
    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scaleEvent = e as PointerScaleEvent;
      final size = context.size;
      setState(() {
        _pinching = true;
        _peek = (_peek * scaleEvent.scale).clamp(1.0, 4.0);
        if (size != null && size.width > 0 && size.height > 0) {
          _peekOrigin = Alignment(
            (scaleEvent.localPosition.dx / size.width) * 2 - 1,
            (scaleEvent.localPosition.dy / size.height) * 2 - 1,
          );
        }
      });
    });
  }

  void _resetPeek() {
    if (_peek == 1.0) return;
    setState(() {
      _pinching = false;
      _peek = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget content = AnimatedScale(
      scale: _isHovered ? widget.scale : 1.0,
      duration: widget.duration,
      curve: Curves.easeOut,
      child: widget.child,
    );

    content = AnimatedScale(
      scale: _peek,
      alignment: _peekOrigin,
      duration: _pinching ? Duration.zero : const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      child: content,
    );

    if (widget.borderRadius != null) {
      content = ClipRRect(
        borderRadius: widget.borderRadius!,
        child: content,
      );
    } else {
      // Keep a peeked image inside its box; no clipping otherwise (hover zoom looks as before).
      content = ClipRect(
        clipBehavior: _peek > 1.0 ? Clip.hardEdge : Clip.none,
        child: content,
      );
    }

    return Listener(
      onPointerSignal: _onPointerSignal,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) {
          setState(() => _isHovered = false);
          _resetPeek();
        },
        child: content,
      ),
    );
  }
}
