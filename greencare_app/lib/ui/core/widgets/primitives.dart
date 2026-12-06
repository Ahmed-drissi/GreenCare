import 'dart:math';

import 'package:flutter/material.dart';

import '../icons/phosphor_icons.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'buttons.dart';

/// Fixed architectural coordinate grid and ambient botanical radial washes.
/// Isolated inside [IgnorePointer] + [RepaintBoundary] so scrolling stays 60fps.
class AmbientCanvas extends StatelessWidget {
  const AmbientCanvas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: c.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _AmbientPainter(colors: c, isDark: isDark),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  const _AmbientPainter({required this.colors, required this.isDark});

  final AppColors colors;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    // Soft radial ambient washes (desaturated botanical emerald & slate water)
    final topRightCenter = Offset(size.width * 0.88, size.height * 0.10);
    final topRightRadius = max(size.width, size.height) * 0.55;
    canvas.drawCircle(
      topRightCenter,
      topRightRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.accent.withValues(alpha: isDark ? 0.14 : 0.08),
            colors.accent.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCircle(center: topRightCenter, radius: topRightRadius),
        ),
    );

    final bottomLeftCenter = Offset(size.width * 0.14, size.height * 0.84);
    final bottomLeftRadius = max(size.width, size.height) * 0.50;
    canvas.drawCircle(
      bottomLeftCenter,
      bottomLeftRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.water.withValues(alpha: isDark ? 0.10 : 0.055),
            colors.water.withValues(alpha: 0),
          ],
        ).createShader(
          Rect.fromCircle(center: bottomLeftCenter, radius: bottomLeftRadius),
        ),
    );

    // Subtle 28px architectural grid
    const step = 28.0;
    final gridPaint = Paint()
      ..color = colors.ink.withValues(alpha: isDark ? 0.032 : 0.028)
      ..strokeWidth = 1;

    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) =>
      old.colors != colors || old.isDark != isDark;
}

/// Small uppercase section label with an optional trailing widget.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Tone tone;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = tone.fg(c);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 9 : 11,
        vertical: dense ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: tone.bg(c),
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 12 : 14, color: fg),
            const SizedBox(width: 5),
          ] else ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: fg,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium!.copyWith(
                  color: fg,
                  fontSize: dense ? 11.5 : 12.5,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ],
      ),
    );
  }
}

/// Bento 2.0 surface panel with 28px corners, 1px specular border, diffused shadow,
/// and cursor-reactive radial spotlight without parent rebuilds.
class Panel extends StatefulWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Gap.lg),
    this.color,
    this.borderColor,
    this.borderRadius = Radii.xl,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double borderRadius;

  @override
  State<Panel> createState() => _PanelState();
}

class _PanelState extends State<Panel> {
  final ValueNotifier<Offset?> _cursor = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(widget.borderRadius);

    return MouseRegion(
      onHover: (e) => _cursor.value = e.localPosition,
      onExit: (_) => _cursor.value = null,
      child: Container(
        decoration: BoxDecoration(
          color: widget.color ?? c.surface,
          borderRadius: radius,
          border: Border.all(color: widget.borderColor ?? c.hairline),
          boxShadow: [
            BoxShadow(
              color: c.shadow,
              blurRadius: 36,
              offset: const Offset(0, 16),
              spreadRadius: -20,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              // Subtle top-edge inner specular highlight
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 1,
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.7),
                  ),
                ),
              ),
              // Cursor spotlight overlay (isolated ValueListenableBuilder)
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<Offset?>(
                    valueListenable: _cursor,
                    builder: (context, pos, _) {
                      if (pos == null) return const SizedBox.shrink();
                      return CustomPaint(
                        painter: _SpotlightPainter(
                          center: pos,
                          color: c.accent.withValues(
                            alpha: isDark ? 0.09 : 0.055,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: widget.padding,
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({required this.center, required this.color});

  final Offset center;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 190.0;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.center != center || old.color != color;
}

/// 240-degree custom arc gauge with rounded ends and animated sweep.
class RadialGauge extends StatelessWidget {
  const RadialGauge({
    super.key,
    required this.value,
    required this.color,
    this.size = 86,
    this.strokeWidth = 7,
    this.child,
  });

  final double value;
  final Color color;
  final double size;
  final double strokeWidth;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, animVal, inner) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _RadialGaugePainter(
              value: animVal,
              color: color,
              trackColor: c.surfaceMuted,
              strokeWidth: strokeWidth,
            ),
            child: Center(child: inner),
          ),
        );
      },
      child: child,
    );
  }
}

class _RadialGaugePainter extends CustomPainter {
  const _RadialGaugePainter({
    required this.value,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double value;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    const startAngle = 150 * pi / 180;
    const totalSweep = 240 * pi / 180;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - strokeWidth) / 2,
    );

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, totalSweep, false, trackPaint);

    if (value > 0.005) {
      final activeSweep = totalSweep * value;
      final activePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, startAngle, activeSweep, false, activePaint);
    }
  }

  @override
  bool shouldRepaint(_RadialGaugePainter old) =>
      old.value != value ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}

/// Vertical glass reservoir visualizer with curved meniscus & 20% threshold mark.
class LiquidTankVisualizer extends StatelessWidget {
  const LiquidTankVisualizer({
    super.key,
    required this.ratio,
    required this.color,
    this.width = 64,
    this.height = 108,
    this.lowThreshold = 0.20,
  });

  final double ratio;
  final Color color;
  final double width;
  final double height;
  final double lowThreshold;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: ratio.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      builder: (context, animRatio, _) {
        return SizedBox(
          width: width,
          height: height,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _LiquidTankPainter(
                ratio: animRatio,
                color: color,
                bg: c.surface,
                border: c.hairline,
                warning: c.warning,
                lowThreshold: lowThreshold,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LiquidTankPainter extends CustomPainter {
  const _LiquidTankPainter({
    required this.ratio,
    required this.color,
    required this.bg,
    required this.border,
    required this.warning,
    required this.lowThreshold,
  });

  final double ratio;
  final Color color;
  final Color bg;
  final Color border;
  final Color warning;
  final double lowThreshold;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    );
    canvas.drawRRect(rrect, Paint()..color = bg);

    canvas.save();
    canvas.clipRRect(rrect);

    if (ratio > 0.01) {
      final fillTop = size.height * (1 - ratio);
      final wavePath = Path()
        ..moveTo(0, fillTop)
        ..quadraticBezierTo(
          size.width * 0.25,
          fillTop - 3.5,
          size.width * 0.5,
          fillTop,
        )
        ..quadraticBezierTo(
          size.width * 0.75,
          fillTop + 3.5,
          size.width,
          fillTop,
        )
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();

      canvas.drawPath(
        wavePath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.78),
              color.withValues(alpha: 0.96),
            ],
          ).createShader(
            Rect.fromLTWH(0, fillTop - 4, size.width, size.height - fillTop + 4),
          ),
      );

      // Meniscus surface highlight
      final surfacePath = Path()
        ..moveTo(0, fillTop)
        ..quadraticBezierTo(
          size.width * 0.25,
          fillTop - 3.5,
          size.width * 0.5,
          fillTop,
        )
        ..quadraticBezierTo(
          size.width * 0.75,
          fillTop + 3.5,
          size.width,
          fillTop,
        );
      canvas.drawPath(
        surfacePath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Specular glass streak on left side
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, 8, 4, size.height - 16),
        const Radius.circular(2),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );

    canvas.restore();

    // Threshold line (20%)
    final threshY = size.height * (1 - lowThreshold);
    canvas.drawLine(
      Offset(4, threshY),
      Offset(size.width - 4, threshY),
      Paint()
        ..color = warning.withValues(alpha: 0.7)
        ..strokeWidth = 1.2,
    );

    // Graduation ticks on right edge
    final tickPaint = Paint()
      ..color = border
      ..strokeWidth = 1.2;
    for (final mark in [0.25, 0.5, 0.75]) {
      final y = size.height * mark;
      canvas.drawLine(
        Offset(size.width - 10, y),
        Offset(size.width - 2, y),
        tickPaint,
      );
    }

    // Outer 1px border
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_LiquidTankPainter old) =>
      old.ratio != ratio ||
      old.color != color ||
      old.bg != bg ||
      old.border != border;
}

/// Composed empty state: concentric rings + icon, title, body, action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.tone = Tone.accent,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.xl, vertical: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            height: 96,
            child: CustomPaint(
              painter: _RingsPainter(tone.fg(c)),
              child: Center(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: tone.bg(c),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: tone.fg(c), size: 22),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.lg),
          Text(title, style: text.titleLarge),
          const SizedBox(height: Gap.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Text(body, style: text.bodyMedium),
          ),
          if (action != null) ...[
            const SizedBox(height: Gap.xl),
            action!,
          ],
        ],
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 0; i < 3; i++) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = color.withValues(alpha: 0.22 - i * 0.06);
      canvas.drawCircle(center, 28.0 + i * 10, p);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.color != color;
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.title,
    required this.body,
    required this.retryLabel,
    required this.onRetry,
  });

  final String title;
  final String body;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: PhosphorIconsRegular.wifiHigh,
      title: title,
      body: body,
      tone: Tone.critical,
      action: GhostButton(
        label: retryLabel,
        icon: PhosphorIconsRegular.arrowsClockwise,
        onPressed: onRetry,
      ),
    );
  }
}

/// Interactive trend sparkline with dashed min/max guides, gradient fill,
/// glowing endpoint, and hover/drag scrub readout.
class Sparkline extends StatefulWidget {
  const Sparkline({
    super.key,
    required this.values,
    required this.color,
    this.height = 56,
    this.unit = '°C',
  });

  final List<double> values;
  final Color color;
  final double height;
  final String unit;

  @override
  State<Sparkline> createState() => _SparklineState();
}

class _SparklineState extends State<Sparkline> {
  final ValueNotifier<int?> _hoverIndex = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _hoverIndex.dispose();
    super.dispose();
  }

  void _updateHover(Offset localPos, double width) {
    if (widget.values.length < 2 || width <= 0) return;
    final ratio = (localPos.dx / width).clamp(0.0, 1.0);
    final idx = (ratio * (widget.values.length - 1)).round();
    _hoverIndex.value = idx.clamp(0, widget.values.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return MouseRegion(
            cursor: SystemMouseCursors.precise,
            onHover: (e) => _updateHover(e.localPosition, w),
            onExit: (_) => _hoverIndex.value = null,
            child: GestureDetector(
              onTapDown: (d) => _updateHover(d.localPosition, w),
              onHorizontalDragUpdate: (d) => _updateHover(d.localPosition, w),
              onHorizontalDragEnd: (_) => _hoverIndex.value = null,
              child: SizedBox(
                height: widget.height,
                width: double.infinity,
                child: ValueListenableBuilder<int?>(
                  valueListenable: _hoverIndex,
                  builder: (context, idx, _) {
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _SparkPainter(
                                widget.values,
                                widget.color,
                                c.hairline,
                                idx,
                              ),
                            ),
                          ),
                        ),
                        if (idx != null && idx < widget.values.length)
                          Positioned(
                            top: -16,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: c.ink,
                                borderRadius: BorderRadius.circular(Radii.pill),
                              ),
                              child: Text(
                                '${widget.values[idx].toStringAsFixed(1)}${widget.unit}',
                                style: AppTheme.mono(
                                  size: 10.5,
                                  weight: FontWeight.w600,
                                  color: c.canvas,
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, this.guideColor, this.hoverIndex);
  final List<double> values;
  final Color color;
  final Color guideColor;
  final int? hoverIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce(min);
    final hi = values.reduce(max);
    final span = (hi - lo).abs() < 0.001 ? 1.0 : hi - lo;

    // Dashed upper and lower bounds
    final dashPaint = Paint()
      ..color = guideColor.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (final y in [4.0, size.height - 4.0]) {
      for (double x = 0; x < size.width; x += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(min(x + 3, size.width), y),
          dashPaint,
        );
      }
    }

    Offset pt(int i) => Offset(
          i / (values.length - 1) * size.width,
          size.height - ((values[i] - lo) / span) * (size.height - 10) - 5,
        );

    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p0 = pt(i - 1);
      final p1 = pt(i);
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(pt(values.length - 1).dx, pt(values.length - 1).dy);

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.9
        ..strokeCap = StrokeCap.round,
    );

    final activeIdx = hoverIndex ?? (values.length - 1);
    final focusPt = pt(activeIdx);

    if (hoverIndex != null) {
      canvas.drawLine(
        Offset(focusPt.dx, 0),
        Offset(focusPt.dx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..strokeWidth = 1,
      );
    }

    canvas.drawCircle(
      focusPt,
      6,
      Paint()..color = color.withValues(alpha: 0.20),
    );
    canvas.drawCircle(focusPt, 3.2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.values != values ||
      old.color != color ||
      old.guideColor != guideColor ||
      old.hoverIndex != hoverIndex;
}

/// Initials monogram (no generic avatar icons).
class Monogram extends StatelessWidget {
  const Monogram({super.key, required this.initials, this.size = 40});
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.accentSoft, c.surfaceMuted],
        ),
        border: Border.all(color: c.hairline),
      ),
      child: Text(
        initials,
        style: Theme.of(context).textTheme.labelLarge!.copyWith(
              color: c.accent,
              fontSize: size * 0.36,
            ),
      ),
    );
  }
}

/// Thin linear meter with rounded ends.
class Meter extends StatelessWidget {
  const Meter({
    super.key,
    required this.value,
    required this.color,
    this.height = 6,
    this.marker,
  });

  /// 0-1.
  final double value;
  final Color color;
  final double height;

  /// Optional 0-1 threshold marker.
  final double? marker;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: height + 4,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(height),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              height: height,
              width: box.maxWidth * value.clamp(0, 1),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(height),
              ),
            ),
            if (marker != null)
              Positioned(
                left: (box.maxWidth * marker!.clamp(0, 1) - 1)
                    .clamp(0.0, max(0.0, box.maxWidth - 2)),
                child: Container(width: 2, height: height + 4, color: c.ink),
              ),
          ],
        ),
      ),
    );
  }
}
