import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_tokens.dart';

/// Shared top bar so every page has the same height, title style and divider.
class AppPageHeader extends StatelessWidget {
  final String title;
  final Widget? leading;
  final List<Widget> actions;
  /// Extra widgets placed right after the title (e.g. the calendar's navigation controls).
  final List<Widget> afterTitle;

  const AppPageHeader({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.afterTitle = const [],
  });

  static const double height = 72;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: AppBlur.card, sigmaY: AppBlur.card),
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
          decoration: BoxDecoration(
            color: AppColors.bg.withValues(alpha: 0.6),
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: AppSpace.md)],
              Text(title, style: AppText.pageTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
              ...afterTitle,
              const Spacer(),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

/// White, high-emphasis action (Upload file, New Chat, New Event, New Job).
class AppPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const AppPrimaryButton({super.key, required this.label, this.icon, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return _AppButton(
      label: label,
      icon: icon,
      onPressed: onPressed,
      background: Colors.white,
      foreground: Colors.black,
      hoverBackground: Colors.white.withValues(alpha: 0.88),
    );
  }
}

/// Quiet action on a raised surface with a hairline border (Today, filters, secondary actions).
class AppSecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool active;

  const AppSecondaryButton({super.key, required this.label, this.icon, this.onPressed, this.active = false});

  @override
  Widget build(BuildContext context) {
    return _AppButton(
      label: label,
      icon: icon,
      onPressed: onPressed,
      background: active ? AppColors.accentSoft : AppColors.surfaceRaised,
      foreground: active ? AppColors.accent : AppColors.textPrimary,
      hoverBackground: active ? AppColors.accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.08),
      border: active ? AppColors.accent.withValues(alpha: 0.35) : AppColors.borderStrong,
    );
  }
}

class _AppButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final Color hoverBackground;
  final Color? border;

  const _AppButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.background,
    required this.foreground,
    required this.hoverBackground,
    this.border,
  });

  @override
  State<_AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<_AppButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.curve,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
          decoration: BoxDecoration(
            color: _hovered && enabled ? widget.hoverBackground : widget.background,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: widget.border != null ? Border.all(color: widget.border!) : null,
          ),
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.icon != null) ...[
                  Icon(widget.icon, size: 16, color: widget.foreground),
                  const SizedBox(width: AppSpace.sm),
                ],
                Text(widget.label,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: widget.foreground)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Frosted glass card with a soft sheen and a hover lift; the standard container for widgets.
class GlassCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool hoverLift;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.xl),
    this.radius = AppRadius.xl,
    this.hoverLift = true,
  });

  @override
  State<GlassCard> createState() => _GlassCardState();
}

class _GlassCardState extends State<GlassCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final lifted = widget.hoverLift && _hovered;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.curve,
        transform: Matrix4.translationValues(0, lifted ? -2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: lifted ? 0.45 : 0.25),
              blurRadius: lifted ? 28 : 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: AppBlur.card, sigmaY: AppBlur.card),
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.curve,
              padding: widget.padding,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(color: lifted ? AppColors.borderStrong : AppColors.border),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.05),
                    AppColors.surface.withValues(alpha: 0.7),
                  ],
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Consistent "nothing here" block with an optional action.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(icon, size: 20, color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpace.md),
          Text(title, style: AppText.bodySmall.copyWith(fontWeight: FontWeight.w600), textAlign: TextAlign.center),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(subtitle!, style: AppText.caption.copyWith(color: AppColors.textTertiary), textAlign: TextAlign.center),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: AppSpace.lg),
            AppSecondaryButton(label: actionLabel!, icon: Icons.refresh, onPressed: onAction),
          ],
        ],
      ),
    );
  }
}
