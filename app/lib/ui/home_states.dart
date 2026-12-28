import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.controller,
    required this.onOpenLibrary,
    this.compact = false,
  });

  final MeetingController controller;
  final VoidCallback onOpenLibrary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = compact || constraints.maxWidth < 760;
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _HeroWave(),
            const SizedBox(height: 24),
            const AppPill(
              label: '本地离线 · 无需上传',
              icon: Icons.lock_outline_rounded,
              bg: AppColors.successBg,
              border: AppColors.successLine,
              fg: AppColors.successInk,
              fontSize: 11.5,
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            const SizedBox(height: 20),
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: '把每一句话，\n'),
                  const TextSpan(text: '留在'),
                  TextSpan(
                    text: '时间',
                    style: TextStyle(
                      backgroundColor: AppColors.amberSoft.withValues(
                        alpha: 0.9,
                      ),
                      color: AppColors.ink,
                    ),
                  ),
                  const TextSpan(text: '里。'),
                ],
              ),
              textAlign: TextAlign.center,
              style: serif(
                size: narrow ? 36 : 48,
                weight: FontWeight.w700,
                color: AppColors.ink,
                height: 1.32,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Text(
                '录下会议，文字会随声音实时浮现；回放时像歌词一样逐词滚动，点击或滑动任意一句，就能回到那一刻的语音。',
                textAlign: TextAlign.center,
                style: sans(
                  size: narrow ? 13.5 : 14.5,
                  color: AppColors.inkSoft,
                  height: 1.85,
                ),
              ),
            ),
            const SizedBox(height: 28),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                _PrimaryCta(
                  label: '开始录音',
                  icon: Icons.mic_rounded,
                  onTap: c.busy ? null : () => unawaited(c.startRecording()),
                ),
                _SecondaryCta(
                  label: '导入音频',
                  icon: Icons.upload_file_rounded,
                  onTap: c.busy ? null : () => unawaited(c.importAudio()),
                ),
                _TextCta(label: '浏览模型库', onTap: onOpenLibrary),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              '默认内置中文模型 · 另有 ${kModelCatalog.length - 1} 个模型可按需下载',
              style: sans(size: 11.5, color: AppColors.inkMuted),
            ),
            const SizedBox(height: 34),
            if (narrow)
              Column(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _featureCards()[0],
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _featureCards()[1],
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: _featureCards()[2],
                  ),
                ],
              )
            else
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _featureCards()[0]),
                    const SizedBox(width: 12),
                    Expanded(child: _featureCards()[1]),
                    const SizedBox(width: 12),
                    Expanded(child: _featureCards()[2]),
                  ],
                ),
              ),
          ],
        );

        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: narrow ? 16 : 32,
            vertical: 18,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 36),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _featureCards() => const [
    _FeatureCard(
      icon: Icons.graphic_eq_rounded,
      tint: AppColors.accentSoft,
      iconColor: AppColors.accentDeep,
      title: '实时转写',
      desc: '40 ms 音频分片流入识别引擎，边说边出字，标点与断句自动整理。',
    ),
    _FeatureCard(
      icon: Icons.lyrics_rounded,
      tint: AppColors.amberSoft,
      iconColor: AppColors.amberInk,
      title: '歌词式回放',
      desc: '播放时逐词高亮并自动居中滚动；点文字或滑歌词，录音立刻跟到那句。',
    ),
    _FeatureCard(
      icon: Icons.travel_explore_rounded,
      tint: AppColors.successBg,
      iconColor: AppColors.successInk,
      title: '自动语种',
      desc: 'tinylid 听声辨语，自动下载并热切换对应模型，中英日韩等 75 种语言。',
    ),
  ];
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.tint,
    required this.iconColor,
    required this.title,
    required this.desc,
  });

  final IconData icon;
  final Color tint;
  final Color iconColor;
  final String title;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(height: 11),
          Text(
            title,
            style: sans(
              size: 13.5,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            desc,
            style: sans(size: 11.5, color: AppColors.inkMuted, height: 1.6),
          ),
        ],
      ),
    );
  }
}

class _PrimaryCta extends StatelessWidget {
  const _PrimaryCta({required this.label, required this.icon, this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return HoverBuilder(
      enabled: enabled,
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 26),
          decoration: BoxDecoration(
            color: enabled
                ? (hovered ? AppColors.accentDeep : AppColors.accent)
                : AppColors.lineStrong,
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: AppColors.accent.withValues(
                  alpha: enabled ? (hovered ? 0.42 : 0.3) : 0,
                ),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: AppColors.cream),
              const SizedBox(width: 8),
              Text(
                label,
                style: sans(
                  size: 14,
                  weight: FontWeight.w700,
                  color: AppColors.cream,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecondaryCta extends StatelessWidget {
  const _SecondaryCta({required this.label, required this.icon, this.onTap});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return HoverBuilder(
      enabled: enabled,
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(
            color: hovered
                ? AppColors.surface
                : AppColors.surface.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: hovered ? AppColors.inkSoft : AppColors.lineStrong,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppColors.inkSoft),
              const SizedBox(width: 8),
              Text(
                label,
                style: sans(
                  size: 14,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextCta extends StatelessWidget {
  const _TextCta({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          child: Text(
            '$label →',
            style: sans(
              size: 13.5,
              weight: FontWeight.w600,
              color: hovered ? AppColors.accent : AppColors.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroWave extends StatefulWidget {
  const _HeroWave();

  @override
  State<_HeroWave> createState() => _HeroWaveState();
}

class _HeroWaveState extends State<_HeroWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 380,
      height: 56,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) =>
            CustomPaint(painter: _HeroWavePainter(_anim.value)),
      ),
    );
  }
}

class _HeroWavePainter extends CustomPainter {
  _HeroWavePainter(this.phase);

  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const barW = 3.2;
    const gap = 4.6;
    final count = ((size.width + gap) / (barW + gap)).floor();
    final totalW = count * barW + (count - 1) * gap;
    final startX = (size.width - totalW) / 2;
    final cy = size.height / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < count; i++) {
      final centerBias = 1 - ((i / (count - 1)) * 2 - 1).abs();
      final w1 = 0.5 + 0.5 * math.sin(phase * math.pi * 2 + i * 0.52);
      final w2 = 0.5 + 0.5 * math.sin(phase * math.pi * 4 - i * 0.33 + 1.4);
      final h =
          5 +
          42 *
              math.pow(centerBias, 0.85) *
              (0.22 + 0.78 * w1 * (0.5 + 0.5 * w2));
      final Color color;
      if (i % 7 == 0) {
        color = AppColors.accent.withValues(alpha: 0.25 + 0.5 * centerBias);
      } else if (i % 3 == 0) {
        color = AppColors.amber.withValues(alpha: 0.35 + 0.55 * centerBias);
      } else {
        color = AppColors.pine.withValues(alpha: 0.16 + 0.34 * centerBias);
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(startX + i * (barW + gap), cy - h / 2, barW, h),
          const Radius.circular(1.8),
        ),
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeroWavePainter old) => old.phase != phase;
}

class ListeningStage extends StatefulWidget {
  const ListeningStage({super.key, required this.controller});

  final MeetingController controller;

  @override
  State<ListeningStage> createState() => _ListeningStageState();
}

class _ListeningStageState extends State<ListeningStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200,
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) => Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Builder(
                        builder: (context) {
                          final p = (_anim.value + i / 3) % 1.0;
                          final s = 96 + 96 * p;
                          return Container(
                            width: s,
                            height: s,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.accent.withValues(
                                  alpha: (1 - p) * 0.32,
                                ),
                                width: 1.5,
                              ),
                            ),
                          );
                        },
                      ),
                    Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [AppColors.accent, AppColors.accentDeep],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.accent.withValues(alpha: 0.34),
                            blurRadius: 30,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.mic_rounded,
                        size: 38,
                        color: AppColors.cream,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '正在聆听…',
              style: serif(
                size: 34,
                weight: FontWeight.w700,
                color: AppColors.ink,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '开始说话，文字会像歌词一样在这里逐句浮现',
              textAlign: TextAlign.center,
              style: sans(size: 13.5, color: AppColors.inkSoft, height: 1.7),
            ),
            const SizedBox(height: 20),
            AppPill(
              label:
                  '${c.autoDetect ? '自动识别语言' : '手动模式'} · ${c.displayLangLabel}',
              icon: c.autoDetect
                  ? Icons.auto_awesome_rounded
                  : Icons.touch_app_rounded,
              bg: AppColors.amberSoft.withValues(alpha: 0.7),
              border: AppColors.amber.withValues(alpha: 0.55),
              fg: AppColors.amberInk,
              fontSize: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                c.autoDetect
                    ? 'tinylid 会在你说话约 1 秒后判断语种；如果与当前语言不同，会自动下载并热切换对应模型，再重放刚才的录音。'
                    : '当前使用手动选择的模型。想让它自动判断语言？可在「模型与语言」中开启自动识别。',
                textAlign: TextAlign.center,
                style: sans(
                  size: 11.5,
                  color: AppColors.inkMuted,
                  height: 1.65,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DecodingStage extends StatelessWidget {
  const DecodingStage({super.key, required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.line),
              ),
              child: const Center(
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              c.transcribing ? '正在解码并转写音频…' : '正在准备…',
              style: serif(
                size: 28,
                weight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                '${c.titleOrDefault} · 解码完成后会立即生成歌词式文字稿，并自动识别语种',
                textAlign: TextAlign.center,
                style: sans(size: 12.5, color: AppColors.inkSoft, height: 1.7),
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: 200,
              child: AppProgressBar(
                value: c.fileProgress,
                height: 4,
                color: AppColors.accent,
                background: AppColors.line,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NoSpeechStage extends StatelessWidget {
  const NoSpeechStage({super.key, required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(
                color: AppColors.paperDeep,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.mic_off_rounded,
                size: 32,
                color: AppColors.inkMuted,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '这段录音里没有清晰的人声',
              style: serif(
                size: 28,
                weight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Text(
                '可能是麦克风音量太低，或者文件里只有音乐与噪声。靠近麦克风，再试一次吧。',
                textAlign: TextAlign.center,
                style: sans(size: 12.8, color: AppColors.inkSoft, height: 1.75),
              ),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                _PrimaryCta(
                  label: '重新录音',
                  icon: Icons.mic_rounded,
                  onTap: () => unawaited(c.startRecording()),
                ),
                _SecondaryCta(
                  label: '导入音频',
                  icon: Icons.upload_file_rounded,
                  onTap: () => unawaited(c.importAudio()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
