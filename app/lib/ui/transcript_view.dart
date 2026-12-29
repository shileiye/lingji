import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../services/export_service.dart';
import '../theme/app_theme.dart';

/// Document-style transcript view: paragraph groups with timestamp gutter,
/// clickable lines that seek the native player, and playback follow.
class TranscriptView extends StatefulWidget {
  const TranscriptView({
    super.key,
    required this.controller,
    this.horizontalPadding = 24,
    this.compact = false,
  });

  final MeetingController controller;
  final double horizontalPadding;
  final bool compact;

  @override
  State<TranscriptView> createState() => _TranscriptViewState();
}

class _TranscriptViewState extends State<TranscriptView> {
  final ScrollController _scroll = ScrollController();
  int _lastActive = -2;

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onController);
  }

  @override
  void dispose() {
    c.removeListener(_onController);
    _scroll.dispose();
    super.dispose();
  }

  void _onController() {
    if (!mounted || !_scroll.hasClients) return;
    final active = c.activeLineIndex;
    if (active != _lastActive && active >= 0 && !c.recording) {
      _lastActive = active;
      final target = (active * 92.0 - 140).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = c.lines.where((l) => !l.isTransient).toList();
    final maxWidth = widget.compact ? double.infinity : 760.0;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.horizontalPadding,
            14,
            widget.horizontalPadding,
            6,
          ),
          child: Row(
            children: [
              Text(
                '段落纪要',
                style: sans(
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: AppColors.inkMuted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Container(height: 1, color: AppColors.line)),
              const SizedBox(width: 8),
              Text(
                '点击任意行跳转语音',
                style: sans(size: 10.8, color: AppColors.inkFaint),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(
              widget.horizontalPadding,
              8,
              widget.horizontalPadding,
              28,
            ),
            itemCount: lines.length,
            itemBuilder: (context, i) {
              final line = lines[i];
              final isActive = i == c.activeLineIndex;
              final isPast = c.activeLineIndex >= 0 && i < c.activeLineIndex;
              final text = line.plainText.trim();
              return RepaintBoundary(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => unawaited(c.seekTo(line.start, play: true)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: isActive ? AppColors.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isActive
                            ? AppColors.accent.withValues(alpha: 0.28)
                            : Colors.transparent,
                      ),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 58,
                            child: Text(
                              ExportService.timestamp(line.start),
                              style: sans(
                                size: 11.5,
                                weight: FontWeight.w600,
                                color: isActive
                                    ? AppColors.accentDeep
                                    : AppColors.inkFaint,
                                features: kTabular,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              text,
                              style: sans(
                                size: widget.compact ? 14.5 : 15.5,
                                height: 1.7,
                                weight: isActive
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: isActive
                                    ? AppColors.ink
                                    : AppColors.ink.withValues(
                                        alpha: isPast ? 0.45 : 0.72,
                                      ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
