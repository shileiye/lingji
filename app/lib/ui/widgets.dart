import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    const factors = [0.36, 0.6, 0.9, 0.64, 0.38];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.accent, AppColors.accentDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.32),
            blurRadius: size * 0.36,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final f in factors)
              Container(
                width: size * 0.07,
                height: size * f * 0.62,
                margin: EdgeInsets.symmetric(horizontal: size * 0.034),
                decoration: BoxDecoration(
                  color: AppColors.cream,
                  borderRadius: BorderRadius.circular(size * 0.05),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class HoverBuilder extends StatefulWidget {
  const HoverBuilder({super.key, required this.builder, this.enabled = true});

  final Widget Function(BuildContext context, bool hovered) builder;
  final bool enabled;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) {
        if (widget.enabled) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: widget.builder(context, _hovered && widget.enabled),
    );
  }
}

class AppPill extends StatelessWidget {
  const AppPill({
    super.key,
    required this.label,
    this.icon,
    this.bg = AppColors.paper,
    this.border = AppColors.line,
    this.fg = AppColors.inkSoft,
    this.fontSize = 11.5,
    this.fontWeight = FontWeight.w600,
    this.padding = const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
  });

  final String label;
  final IconData? icon;
  final Color bg;
  final Color border;
  final Color fg;
  final double fontSize;
  final FontWeight fontWeight;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: fontSize + 2, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: sans(
              size: fontSize,
              weight: fontWeight,
              color: fg,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class SoftIconButton extends StatelessWidget {
  const SoftIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.dark = false,
    this.size = 38,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool dark;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: HoverBuilder(
        enabled: enabled,
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: hovered
                  ? (dark
                        ? AppColors.cream.withValues(alpha: 0.10)
                        : AppColors.ink.withValues(alpha: 0.06))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 19,
              color: !enabled
                  ? AppColors.inkFaint
                  : (dark ? AppColors.cream : AppColors.inkSoft),
            ),
          ),
        ),
      ),
    );
  }
}

class MiniSwitch extends StatelessWidget {
  const MiniSwitch({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      button: true,
      enabled: enabled,
      toggled: value,
      label: value ? '自动识别语言已开启，点击切换为手动模式' : '自动识别语言已关闭，点击开启自动识别',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: 46,
          height: 26,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: value ? AppColors.accent : AppColors.lineStrong,
            borderRadius: BorderRadius.circular(13),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink.withValues(alpha: 0.18),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.height = 5,
    this.color = AppColors.accent,
    this.background = AppColors.line,
  });

  final double? value;
  final double height;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: background,
        color: color,
      ),
    );
  }
}

/// Deterministic, interactive waveform used as both decoration and scrubber.
class WaveformScrubber extends StatefulWidget {
  const WaveformScrubber({
    super.key,
    required this.progress,
    this.live = false,
    this.level = 0,
    this.phase = 0,
    this.enabled = false,
    this.activeColor = AppColors.pine,
    this.idleColor = AppColors.lineStrong,
    this.height = 48,
    this.onScrubStart,
    this.onScrubUpdate,
    this.onScrubEnd,
  });

  final double progress;
  final bool live;
  final double level;
  final double phase;
  final bool enabled;
  final Color activeColor;
  final Color idleColor;
  final double height;
  final ValueChanged<double>? onScrubStart;
  final ValueChanged<double>? onScrubUpdate;
  final ValueChanged<double>? onScrubEnd;

  @override
  State<WaveformScrubber> createState() => _WaveformScrubberState();
}

class _WaveformScrubberState extends State<WaveformScrubber> {
  bool _dragging = false;
  double _frac = 0;

  double _at(Offset local, double width) =>
      width <= 0 ? 0 : (local.dx / width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final enabled = widget.enabled && width > 0;
        return MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: enabled
                ? (d) {
                    final f = _at(d.localPosition, width);
                    widget.onScrubStart?.call(f);
                    widget.onScrubEnd?.call(f);
                  }
                : null,
            onHorizontalDragStart: enabled
                ? (d) {
                    final f = _at(d.localPosition, width);
                    setState(() {
                      _dragging = true;
                      _frac = f;
                    });
                    widget.onScrubStart?.call(f);
                  }
                : null,
            onHorizontalDragUpdate: enabled
                ? (d) {
                    final f = _at(d.localPosition, width);
                    setState(() => _frac = f);
                    widget.onScrubUpdate?.call(f);
                  }
                : null,
            onHorizontalDragEnd: enabled
                ? (_) {
                    final f = _frac;
                    setState(() => _dragging = false);
                    widget.onScrubEnd?.call(f);
                  }
                : null,
            onHorizontalDragCancel: enabled
                ? () {
                    setState(() => _dragging = false);
                    widget.onScrubEnd?.call(_frac);
                  }
                : null,
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: CustomPaint(
                painter: _WavePainter(
                  progress: _dragging ? _frac : widget.progress.clamp(0.0, 1.0),
                  live: widget.live,
                  level: widget.level.clamp(0.0, 1.0),
                  phase: widget.phase,
                  activeColor: widget.activeColor,
                  idleColor: widget.idleColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.progress,
    required this.live,
    required this.level,
    required this.phase,
    required this.activeColor,
    required this.idleColor,
  });

  final double progress;
  final bool live;
  final double level;
  final double phase;
  final Color activeColor;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barW = 3.0;
    const gap = 3.0;
    final count = ((size.width + gap) / (barW + gap)).floor().clamp(12, 120);
    final totalW = count * barW + (count - 1) * gap;
    final startX = (size.width - totalW) / 2;
    final cy = size.height / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    final p = phase * math.pi * 2;
    for (var i = 0; i < count; i++) {
      final t = count == 1 ? 0.0 : i / (count - 1);
      final base =
          0.26 +
          0.52 * (math.sin(i * 1.31 + 0.7) * 0.5 + 0.5) +
          0.22 * (math.sin(i * 0.47 + 2.1) * 0.5 + 0.5);
      double h;
      Color color;
      if (live) {
        final osc =
            0.5 +
            0.5 * math.sin(p * 2 + i * 0.82 + math.sin(i * 0.27 + p) * 1.8);
        final env = 0.35 + 0.65 * level;
        h = size.height * (0.10 + 0.86 * base * env * (0.45 + 0.55 * osc));
        color = activeColor.withValues(
          alpha: (0.32 + 0.68 * osc * env).clamp(0.22, 1.0),
        );
      } else {
        h = size.height * (0.16 + 0.70 * base);
        color = t <= progress ? activeColor : idleColor;
      }
      h = h.clamp(3.0, size.height);
      final x = startX + i * (barW + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, cy - h / 2, barW, h),
          const Radius.circular(1.6),
        ),
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.progress != progress ||
      old.live != live ||
      old.level != level ||
      old.phase != phase ||
      old.activeColor != activeColor ||
      old.idleColor != idleColor;
}

String weekdayZh(DateTime d) {
  const names = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
  return names[(d.weekday - 1).clamp(0, 6)];
}

String shortDateLabel(int? ms) {
  final d = ms == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  final base = '${d.month}月${d.day}日 $hh:$mm';
  return d.year == now.year ? base : '${d.year}年$base';
}

String fullDateLabel(int? ms) {
  final d = ms == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}年${d.month}月${d.day}日 ${weekdayZh(d)}';
}
