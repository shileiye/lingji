import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

class ControlDock extends StatefulWidget {
  const ControlDock({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final MeetingController controller;
  final bool compact;

  @override
  State<ControlDock> createState() => _ControlDockState();
}

class _ControlDockState extends State<ControlDock>
    with TickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  late final AnimationController _pulseCtrl;
  double? _scrubFraction;
  bool _scrubWasPlaying = false;

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..repeat();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _onScrubStart(double f) {
    setState(() {
      _scrubFraction = f;
      _scrubWasPlaying = c.isPlaying;
    });
  }

  void _onScrubUpdate(double f) {
    setState(() => _scrubFraction = f);
  }

  void _onScrubEnd(double f) {
    final target = f * c.duration;
    setState(() => _scrubFraction = null);
    unawaited(c.seekTo(target, play: _scrubWasPlaying));
  }

  @override
  Widget build(BuildContext context) {
    final isRec = c.recording;
    final processing = c.processing;
    final transcribing = c.transcribing;
    final hasAudio = c.audioAvailable && !isRec;
    final canRecord = c.isReady && !processing && !transcribing;
    final displayPos = _scrubFraction != null && c.duration > 0
        ? _scrubFraction! * c.duration
        : (isRec || processing ? c.duration : (hasAudio ? c.position : 0.0));

    final timerBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isRec
              ? (c.recordingPaused ? '暂停中 · 已录时长' : '录音时长')
              : processing
              ? '正在收尾'
              : hasAudio
              ? '播放进度'
              : '会议时长',
          style: sans(
            size: 10.5,
            weight: FontWeight.w600,
            color: AppColors.inkMuted,
            letterSpacing: 0.9,
          ),
        ),
        const SizedBox(height: 3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatDuration(displayPos),
              style: sans(
                size: 23,
                weight: FontWeight.w600,
                color: AppColors.ink,
                features: kTabular,
                height: 1.1,
              ),
            ),
            if (hasAudio && c.duration > 0.05) ...[
              const SizedBox(width: 5),
              Text(
                '/ ${formatDuration(c.duration)}',
                style: sans(
                  size: 12,
                  weight: FontWeight.w500,
                  color: AppColors.inkMuted,
                  features: kTabular,
                ),
              ),
            ],
          ],
        ),
      ],
    );

    final recordButton = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RecordButton(
          recording: isRec,
          processing: processing,
          transcribing: transcribing,
          enabled: canRecord,
          pulse: _pulseCtrl,
          onTap: () {
            if (isRec) {
              unawaited(c.stopRecording());
            } else if (canRecord) {
              unawaited(c.startRecording());
            }
          },
        ),
        if (isRec) ...[
          const SizedBox(width: 6),
          _PauseRecordButton(
            paused: c.recordingPaused,
            onTap: () => unawaited(
              c.recordingPaused ? c.resumeRecording() : c.pauseRecording(),
            ),
          ),
        ] else if (c.canContinueRecording) ...[
          const SizedBox(width: 6),
          _ContinueRecordButton(
            onTap: () => unawaited(c.continueRecording()),
          ),
        ],
      ],
    );

    final playbackButtons = hasAudio
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PlayButton(
                playing: c.isPlaying,
                onTap: () => unawaited(c.togglePlay()),
              ),
              const SizedBox(width: 8),
              _SpeedButton(rate: c.rate, onTap: () => unawaited(c.cycleRate())),
              const SizedBox(width: 4),
              SoftIconButton(
                icon: Icons.restart_alt_rounded,
                tooltip: '重新识别语音文本',
                size: 36,
                onTap: c.busy ? null : () => unawaited(c.retranscribeCurrent()),
              ),
            ],
          )
        : const SizedBox.shrink();

    Widget waveform() {
      if (isRec) {
        return AnimatedBuilder(
          animation: _waveCtrl,
          builder: (context, _) => WaveformScrubber(
            progress: 1,
            live: true,
            level: c.liveLevel,
            phase: _waveCtrl.value,
            enabled: false,
            activeColor: AppColors.accent,
            idleColor: AppColors.accent.withValues(alpha: 0.35),
            height: 46,
          ),
        );
      }
      if (processing) {
        return WaveformScrubber(
          progress: 1,
          live: true,
          level: 0.28,
          phase: 0.15,
          enabled: false,
          activeColor: AppColors.accent.withValues(alpha: 0.6),
          idleColor: AppColors.accent.withValues(alpha: 0.2),
          height: 46,
        );
      }
      if (hasAudio) {
        return WaveformScrubber(
          progress: _scrubFraction ?? c.progress,
          enabled: true,
          activeColor: AppColors.pine,
          idleColor: AppColors.lineStrong,
          height: 46,
          onScrubStart: _onScrubStart,
          onScrubUpdate: _onScrubUpdate,
          onScrubEnd: _onScrubEnd,
        );
      }
      return WaveformScrubber(
        progress: 0,
        enabled: false,
        activeColor: AppColors.lineStrong,
        idleColor: AppColors.line.withValues(alpha: 0.95),
        height: 46,
      );
    }

    Widget statusRow() {
      if (isRec) {
        return Row(
          children: [
            if (c.recordingPaused)
              const Icon(
                Icons.pause_circle_filled_rounded,
                size: 11,
                color: AppColors.amber,
              )
            else
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (context, _) => Opacity(
                  opacity: 0.35 + 0.65 * (1 - _pulseCtrl.value),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                c.recordingPaused
                    ? '录音已暂停 · 音频与文字已保存，点击继续接着录'
                    : '正在聆听 · ${c.displayLangLabel}${c.autoDetect ? ' · 自动识别语言' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(
                  size: 11.5,
                  weight: FontWeight.w500,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
            if (c.autoDetect) ...[
              const SizedBox(width: 8),
              Text(
                'tinylid 监听中',
                style: sans(size: 10.5, color: AppColors.inkMuted),
              ),
            ],
          ],
        );
      }
      if (processing) {
        return Row(
          children: [
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '正在整理全文与标点…',
              style: sans(
                size: 11.5,
                weight: FontWeight.w500,
                color: AppColors.inkSoft,
              ),
            ),
          ],
        );
      }
      if (hasAudio) {
        return Row(
          children: [
            Expanded(
              child: Text(
                c.isPlaying
                    ? '正在播放 · ${c.displayLangLabel}'
                    : '已暂停 · 点击文字、滚动歌词或拖动波形定位',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sans(
                  size: 11.5,
                  color: c.isPlaying ? AppColors.inkSoft : AppColors.inkMuted,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${c.rate}x',
              style: sans(
                size: 10.5,
                color: AppColors.inkMuted,
                features: kTabular,
              ),
            ),
          ],
        );
      }
      if (transcribing) {
        final p = c.fileProgress ?? 0;
        return Row(
          children: [
            Expanded(
              child: AppProgressBar(
                value: c.fileProgress,
                height: 4,
                color: AppColors.accent,
                background: AppColors.line,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '${(p * 100).round()}%',
              style: sans(
                size: 11,
                weight: FontWeight.w600,
                color: AppColors.ink,
                features: kTabular,
              ),
            ),
          ],
        );
      }
      return Row(
        children: [
          Expanded(
            child: Text(
              c.autoDetect
                  ? '默认内置中文模型 · 自动识别语言'
                  : '${c.displayLangLabel} · ${c.displayModel?.name ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: sans(size: 11.5, color: AppColors.inkMuted),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '40 ms 流式分片',
            style: sans(size: 10.5, color: AppColors.inkMuted),
          ),
        ],
      );
    }

    final waveBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [waveform(), const SizedBox(height: 6), statusRow()],
    );

    final container = Container(
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 14 : 18,
        vertical: widget.compact ? 14 : 16,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.line),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink.withValues(alpha: 0.07),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 600;
          if (narrow) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    recordButton,
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: timerBlock,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: playbackButtons,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                waveBlock,
              ],
            );
          }
          return Row(
            children: [
              recordButton,
              const SizedBox(width: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 118),
                child: timerBlock,
              ),
              const SizedBox(width: 22),
              Expanded(child: waveBlock),
              if (hasAudio) ...[const SizedBox(width: 16), playbackButtons],
            ],
          );
        },
      ),
    );

    return container;
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.recording,
    required this.processing,
    required this.transcribing,
    required this.enabled,
    required this.pulse,
    required this.onTap,
  });

  final bool recording;
  final bool processing;
  final bool transcribing;
  final bool enabled;
  final Animation<double> pulse;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blocked = !enabled && !recording;
    final active = enabled || recording;
    final bg = recording
        ? AppColors.pine
        : (processing || transcribing)
        ? AppColors.lineStrong
        : AppColors.accent;

    Widget inner;
    if (processing || transcribing) {
      inner = const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          color: AppColors.cream,
        ),
      );
    } else if (recording) {
      inner = Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(5),
        ),
      );
    } else {
      inner = const Icon(Icons.mic_rounded, size: 26, color: AppColors.cream);
    }

    final tip = recording
        ? '停止录音'
        : processing
        ? '正在整理全文'
        : transcribing
        ? '正在转写音频'
        : '开始录音';

    return Tooltip(
      message: tip,
      child: HoverBuilder(
        enabled: active,
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: active ? onTap : null,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (recording)
                    AnimatedBuilder(
                      animation: pulse,
                      builder: (context, _) {
                        final v = pulse.value;
                        final s = 58 + 16 * v;
                        return Container(
                          width: s,
                          height: s,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.accent.withValues(
                              alpha: (1 - v) * 0.26,
                            ),
                          ),
                        );
                      },
                    ),
                  AnimatedScale(
                    scale: hovered && !blocked ? 1.05 : 1.0,
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: bg,
                        boxShadow: [
                          BoxShadow(
                            color:
                                (recording ? AppColors.pine : AppColors.accent)
                                    .withValues(alpha: blocked ? 0.0 : 0.34),
                            blurRadius: 22,
                            offset: const Offset(0, 9),
                          ),
                        ],
                      ),
                      child: Center(child: inner),
                    ),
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

class _PauseRecordButton extends StatelessWidget {
  const _PauseRecordButton({required this.paused, required this.onTap});

  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: paused ? '继续录音' : '暂停录音',
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: hovered ? AppColors.paperDeep : AppColors.paper,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.lineStrong),
            ),
            child: Icon(
              paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 22,
              color: paused ? AppColors.pine : AppColors.accentDeep,
            ),
          ),
        ),
      ),
    );
  }
}

class _ContinueRecordButton extends StatelessWidget {
  const _ContinueRecordButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '继续录制当前会议（追加音频与文稿）',
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: hovered ? AppColors.accentSoft : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.accent.withValues(alpha: 0.5)),
            ),
            child: const Icon(
              Icons.mic_none_rounded,
              size: 20,
              color: AppColors.accentDeep,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.playing, required this.onTap});

  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: playing ? '暂停播放' : '播放录音',
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: hovered ? AppColors.pineSoft : AppColors.pine,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.pine.withValues(alpha: 0.25),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 25,
              color: AppColors.cream,
            ),
          ),
        ),
      ),
    );
  }
}

class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.rate, required this.onTap});

  final double rate;
  final VoidCallback onTap;

  String get _label {
    if (rate == rate.roundToDouble()) return '${rate.toStringAsFixed(0)}×';
    return '${rate.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '')}×';
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '切换播放速度',
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hovered ? AppColors.paperDeep : Colors.transparent,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: AppColors.lineStrong),
            ),
            child: Text(
              _label,
              style: sans(
                size: 12,
                weight: FontWeight.w600,
                color: AppColors.inkSoft,
                features: kTabular,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
