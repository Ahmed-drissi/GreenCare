import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

enum Tone { accent, warning, critical, neutral, water }

extension ToneColors on Tone {
  Color fg(AppColors c) => switch (this) {
        Tone.accent => c.accent,
        Tone.warning => c.warning,
        Tone.critical => c.critical,
        Tone.neutral => c.inkMuted,
        Tone.water => c.water,
      };

  Color bg(AppColors c) => switch (this) {
        Tone.accent => c.accentSoft,
        Tone.warning => c.warningSoft,
        Tone.critical => c.criticalSoft,
        Tone.neutral => c.surfaceMuted,
        Tone.water => c.water.withValues(alpha: 0.14),
      };
}

/// Physical push feedback (scale 0.97) for any tappable surface, with
/// pointer cursor support and zero Material splash ripples.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(Radii.md)),
    this.semanticLabel,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final String? semanticLabel;
  final double pressedScale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onTap != null;
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedScale(
          scale: _down && !reduce && enabled ? widget.pressedScale : 1,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onHighlightChanged: (v) => setState(() => _down = v),
              borderRadius: widget.borderRadius,
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary pill button with inner specular top-edge refraction and busy state.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.tone = Tone.accent,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final Tone tone;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null && !busy;
    final bg = tone == Tone.accent ? c.accent : tone.fg(c);
    final fg = tone == Tone.accent ? c.onAccent : c.surface;
    final topHighlight = Color.lerp(bg, Colors.white, 0.14)!;

    return Pressable(
      onTap: enabled ? onPressed : null,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 52,
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
        decoration: BoxDecoration(
          gradient: enabled
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [topHighlight, bg],
                )
              : null,
          color: enabled ? null : c.surfaceMuted,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(
            color: enabled
                ? Colors.white.withValues(alpha: 0.18)
                : c.hairline,
          ),
          boxShadow: [
            if (enabled)
              BoxShadow(
                color: bg.withValues(alpha: 0.28),
                blurRadius: 24,
                offset: const Offset(0, 10),
                spreadRadius: -8,
              ),
          ],
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              _BusyDots(color: fg)
            else if (icon != null) ...[
              Icon(icon, size: 19, color: enabled ? fg : c.inkFaint),
              const SizedBox(width: Gap.sm),
            ],
            if (busy) const SizedBox(width: Gap.md),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge!.copyWith(
                      color: enabled || busy ? fg : c.inkFaint,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small three-dot progress indicator (instead of a generic spinner).
class _BusyDots extends StatefulWidget {
  const _BusyDots({required this.color});
  final Color color;

  @override
  State<_BusyDots> createState() => _BusyDotsState();
}

class _BusyDotsState extends State<_BusyDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final phase = ((_c.value - i * 0.18) % 1.0);
          final o = phase < 0.5 ? 0.35 + phase * 1.3 : 1.0 - (phase - 0.5);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Opacity(
              opacity: o.clamp(0.3, 1.0),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// Secondary outlined pill button with crisp border & tactile scale.
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: label,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: c.hairline),
          color: c.surface,
          boxShadow: [
            BoxShadow(
              color: c.shadow,
              blurRadius: 12,
              offset: const Offset(0, 4),
              spreadRadius: -8,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: c.ink),
              const SizedBox(width: Gap.sm),
            ],
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}

/// Tactile selector pill replacing stock Material ChoiceChip / ActionChip.
class TactileChoicePill extends StatelessWidget {
  const TactileChoicePill({
    super.key,
    required this.label,
    this.onTap,
    this.selected = false,
    this.icon,
    this.dotColor,
    this.dense = false,
    this.mono = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final Color? dotColor;
  final bool dense;
  final bool mono;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final disabled = onTap == null;
    final resolvedDot =
        dotColor ?? (selected ? c.accent : c.inkFaint.withValues(alpha: 0.45));

    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: semanticLabel ?? label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: dense ? 12 : 14,
          vertical: dense ? 7 : 9,
        ),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.surface,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(
            color: selected ? c.accent : c.hairline,
            width: selected ? 1.25 : 1.0,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: c.accent.withValues(alpha: 0.14),
                blurRadius: 12,
                offset: const Offset(0, 4),
                spreadRadius: -4,
              ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: dense ? 14 : 16,
                color: selected ? c.accent : c.inkMuted,
              ),
              const SizedBox(width: 7),
            ] else if (selected || dotColor != null) ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: resolvedDot,
                ),
              ),
              const SizedBox(width: 7),
            ],
            Text(
              label,
              style: (mono
                      ? AppTheme.mono(
                          size: dense ? 12 : 12.5,
                          weight: selected ? FontWeight.w700 : FontWeight.w500,
                        )
                      : text.labelMedium!)
                  .copyWith(
                color: disabled
                    ? c.inkFaint
                    : selected
                        ? c.ink
                        : c.inkMuted,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Option model for [SlidingSegmentedControl].
class SegmentOption<T> {
  const SegmentOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Custom recessed-track segmented control replacing Material SegmentedButton & FilterChip.
class SlidingSegmentedControl<T> extends StatelessWidget {
  const SlidingSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.expand = false,
    this.dense = false,
  });

  final List<SegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    Widget buildItem(SegmentOption<T> opt) {
      final active = opt.value == value;
      final item = Pressable(
        onTap: () => onChanged(opt.value),
        borderRadius: BorderRadius.circular(Radii.md - 2),
        semanticLabel: opt.label,
        pressedScale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: dense ? 11 : 14,
            vertical: dense ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: active ? c.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(Radii.md - 2),
            border: Border.all(
              color: active ? c.hairline : Colors.transparent,
            ),
            boxShadow: [
              if (active)
                BoxShadow(
                  color: c.shadow,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                  spreadRadius: -4,
                ),
            ],
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (opt.icon != null) ...[
                Icon(
                  opt.icon,
                  size: dense ? 14 : 16,
                  color: active ? c.accent : c.inkMuted,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  opt.label,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium!.copyWith(
                    fontSize: dense ? 12 : 13,
                    color: active ? c.ink : c.inkMuted,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return expand ? Expanded(child: item) : item;
    }

    final track = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(Radii.md + 2),
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [for (final opt in options) buildItem(opt)],
      ),
    );

    if (expand) return track;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: track,
    );
  }
}

/// Custom 52x30 precision hardware toggle switch with status core dot.
class HardwareToggleSwitch extends StatelessWidget {
  const HardwareToggleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final onColor = activeColor ?? c.accent;
    final enabled = onChanged != null;

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => onChanged!(!value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 52,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: value ? onColor : c.surfaceMuted,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(
                color: value
                    ? Colors.white.withValues(alpha: 0.18)
                    : c.hairline,
              ),
              boxShadow: [
                if (value)
                  BoxShadow(
                    color: onColor.withValues(alpha: 0.25),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                    spreadRadius: -3,
                  ),
              ],
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: c.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: value ? Colors.transparent : c.hairline,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: c.shadow,
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: value
                          ? onColor
                          : c.inkFaint.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
