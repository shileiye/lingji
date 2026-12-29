import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

class SplashView extends StatefulWidget {
  const SplashView({super.key, required this.controller});

  final MeetingController controller;

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final failed = c.phase == EnginePhase.error;
    final progress = c.initProgress.clamp(0.0, 1.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: AppColors.pine,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.0, -0.35),
                  radius: 1.05,
                  colors: [
                    Color(0xFF2C443B),
                    AppColors.pine,
                    Color(0xFF16211D),
                  ],
                  stops: [0.0, 0.55, 1.0],
                ),
              ),
            ),
            Positioned(
              left: -140,
              top: -120,
              child: Container(
                width: 420,
                height: 420,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.cream.withValues(alpha: 0.04),
                    width: 1.2,
                  ),
                ),
              ),
            ),
            Positioned(
              right: -180,
              bottom: -200,
              child: Container(
                width: 520,
                height: 520,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.cream.withValues(alpha: 0.04),
                    width: 1.2,
                  ),
                ),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 40,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const BrandMark(size: 68),
                      const SizedBox(height: 26),
                      Text(
                        '聆记',
                        style: serif(
                          size: 46,
                          weight: FontWeight.w700,
                          color: AppColors.cream,
                          letterSpacing: 10,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '把会议，听成文字',
                        style: sans(
                          size: 13.5,
                          color: AppColors.creamMuted,
                          letterSpacing: 2.6,
                          weight: FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 34),
                      AnimatedBuilder(
                        animation: _anim,
                        builder: (context, _) => SizedBox(
                          width: 340,
                          height: 54,
                          child: CustomPaint(
                            painter: _SplashWavePainter(
                              phase: _anim.value,
                              active: failed ? false : (c.initProgress > 0),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 30),
                      if (!failed) ...[
                        SizedBox(
                          width: 300,
                          child: Column(
                            children: [
                              AppProgressBar(
                                value: progress,
                                height: 4,
                                color: AppColors.amber,
                                background: AppColors.pineLine,
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      c.initText,
                                      style: sans(
                                        size: 12.5,
                                        color: AppColors.cream,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    '${(progress * 100).round()}%',
                                    style: sans(
                                      size: 12,
                                      color: AppColors.creamMuted,
                                      features: kTabular,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          '首次启动会在本机载入中文模型，无需联网',
                          style: sans(
                            size: 11.5,
                            color: AppColors.creamMuted.withValues(alpha: 0.8),
                          ),
                        ),
                      ] else ...[
                        Container(
                          constraints: const BoxConstraints(maxWidth: 460),
                          padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
                          decoration: BoxDecoration(
                            color: AppColors.cream.withValues(alpha: 0.07),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: AppColors.cream.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.amber,
                                size: 26,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '启动没有成功',
                                style: serif(
                                  size: 19,
                                  weight: FontWeight.w600,
                                  color: AppColors.cream,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                c.bootError ?? '未知错误',
                                textAlign: TextAlign.center,
                                style: sans(
                                  size: 12.5,
                                  color: AppColors.creamMuted,
                                  height: 1.6,
                                ),
                              ),
                              const SizedBox(height: 18),
                              GestureDetector(
                                onTap: c.retryBoot,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.amber,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '重新加载',
                                    style: sans(
                                      size: 13,
                                      weight: FontWeight.w700,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 26,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 13,
                    color: AppColors.creamMuted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'tinyasr · 原生离线引擎 · 语音与文字只留在这台设备',
                    style: sans(
                      size: 11,
                      color: AppColors.creamMuted,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplashWavePainter extends CustomPainter {
  _SplashWavePainter({required this.phase, required this.active});

  final double phase;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const barW = 3.0;
    const gap = 4.0;
    final count = ((size.width + gap) / (barW + gap)).floor();
    final totalW = count * barW + (count - 1) * gap;
    final startX = (size.width - totalW) / 2;
    final cy = size.height / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < count; i++) {
      final centerBias = 1 - ((i / (count - 1)) * 2 - 1).abs();
      final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2 + i * 0.55);
      final wave2 = 0.5 + 0.5 * math.sin(phase * math.pi * 4 - i * 0.31 + 1.2);
      final h = active
          ? 5 + 34 * centerBias * (0.25 + 0.75 * wave * (0.55 + 0.45 * wave2))
          : 5 + 9 * centerBias * (0.4 + 0.6 * wave);
      final alpha = active
          ? 0.24 + 0.42 * centerBias
          : 0.16 + 0.12 * centerBias;
      paint.color = (i.isEven ? AppColors.amber : AppColors.cream).withValues(
        alpha: alpha * 0.72,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(startX + i * (barW + gap), cy - h / 2, barW, h),
          const Radius.circular(1.6),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SplashWavePainter old) =>
      old.phase != phase || old.active != active;
}
