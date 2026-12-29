import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

class Sidebar extends StatelessWidget {
  const Sidebar({
    super.key,
    required this.controller,
    required this.onOpenLibrary,
    required this.onDelete,
    required this.onContinueRecording,
    required this.onCheckUpdate,
    required this.onOpenAllMeetings,
    this.hasUpdate = false,
    this.onAfterAction,
  });

  final MeetingController controller;
  final VoidCallback onOpenLibrary;
  final ValueChanged<MeetingRecord> onDelete;
  final ValueChanged<MeetingRecord> onContinueRecording;
  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenAllMeetings;
  final bool hasUpdate;
  final VoidCallback? onAfterAction;

  @override
  Widget build(BuildContext context) {
    final busy = controller.busy;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.pine,
        border: Border(right: BorderSide(color: Color(0xFF2A3B35))),
      ),
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    const BrandMark(size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '聆记',
                            style: serif(
                              size: 24,
                              weight: FontWeight.w700,
                              color: AppColors.cream,
                              letterSpacing: 3,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'LINGJI · 本地会议笔记',
                            style: sans(
                              size: 9.5,
                              color: AppColors.creamMuted,
                              letterSpacing: 1.15,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              HoverBuilder(
                enabled: !busy,
                builder: (context, hovered) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: busy
                      ? null
                      : () async {
                          await controller.newMeeting();
                          onAfterAction?.call();
                        },
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 150),
                    opacity: busy ? 0.42 : 1,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 46,
                      decoration: BoxDecoration(
                        color: hovered ? Colors.white : AppColors.cream,
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: hovered ? 0.22 : 0.12,
                            ),
                            blurRadius: hovered ? 18 : 10,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.add_rounded,
                            size: 19,
                            color: AppColors.ink,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '新建会议',
                            style: sans(
                              size: 13.5,
                              weight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Text(
                      '最近的会议',
                      style: sans(
                        size: 10.5,
                        weight: FontWeight.w600,
                        color: AppColors.creamMuted,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const Spacer(),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onOpenAllMeetings,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.cream.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.pineLine),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '全部 ${controller.history.length}',
                              style: sans(
                                size: 10.5,
                                color: AppColors.cream,
                                weight: FontWeight.w600,
                                features: kTabular,
                              ),
                            ),
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 12,
                              color: AppColors.creamMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: controller.history.isEmpty
                    ? _EmptyHistory()
                    : ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: controller.history.length,
                        itemBuilder: (context, index) {
                          final m = controller.history[index];
                          return _HistoryTile(
                            record: m,
                            active: controller.currentMeetingId == m.id,
                            enabled: !busy,
                            onTap: () async {
                              await controller.loadMeeting(m);
                              onAfterAction?.call();
                            },
                            onDelete: () => onDelete(m),
                            onContinueRecording: m.hasAudio
                                ? () => onContinueRecording(m)
                                : null,
                          );
                        },
                      ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.cream.withValues(alpha: 0.055),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.pineLine),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: AppColors.mint.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        size: 16,
                        color: AppColors.mint,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '本地优先',
                            style: sans(
                              size: 12,
                              weight: FontWeight.w600,
                              color: AppColors.cream,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '语音与文字只保存在这台设备',
                            style: sans(
                              size: 10.2,
                              color: AppColors.creamMuted,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              HoverBuilder(
                builder: (context, hovered) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onOpenLibrary,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: hovered
                          ? AppColors.cream.withValues(alpha: 0.09)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.pineLine),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.tune_rounded,
                          size: 16,
                          color: AppColors.cream,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            '模型与语言',
                            style: sans(
                              size: 12.5,
                              weight: FontWeight.w600,
                              color: AppColors.cream,
                            ),
                          ),
                        ),
                        Text(
                          '${controller.loadedModels.length} 已加载',
                          style: sans(
                            size: 10,
                            color: AppColors.creamMuted,
                            features: kTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              HoverBuilder(
                builder: (context, hovered) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onCheckUpdate,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: hovered
                          ? AppColors.cream.withValues(alpha: 0.09)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.pineLine),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          hasUpdate
                              ? Icons.upgrade_rounded
                              : Icons.system_update_alt_rounded,
                          size: 16,
                          color: hasUpdate ? AppColors.amber : AppColors.cream,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            hasUpdate ? '发现新版本 · 点击升级' : '检查更新',
                            style: sans(
                              size: 12.5,
                              weight: FontWeight.w600,
                              color: AppColors.cream,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  '聆记 0.2.3 · tinyasr INT4 原生',
                  style: sans(
                    size: 9.5,
                    color: AppColors.creamMuted.withValues(alpha: 0.65),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
        decoration: BoxDecoration(
          color: AppColors.cream.withValues(alpha: 0.035),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.pineLine.withValues(alpha: 0.7)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.graphic_eq_rounded,
              size: 18,
              color: AppColors.creamMuted,
            ),
            const SizedBox(height: 8),
            Text(
              '还没有会议记录',
              style: sans(
                size: 12.5,
                weight: FontWeight.w600,
                color: AppColors.cream,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '录下第一段对话，文字与音频会自动保存在这里。',
              style: sans(size: 11, color: AppColors.creamMuted, height: 1.55),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.record,
    required this.active,
    required this.enabled,
    required this.onTap,
    required this.onDelete,
    this.onContinueRecording,
  });

  final MeetingRecord record;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onContinueRecording;

  @override
  Widget build(BuildContext context) {
    final simpleLang = langDisplay(record.lang).split('（').first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: HoverBuilder(
        enabled: enabled,
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(
              color: active
                  ? AppColors.cream.withValues(alpha: 0.115)
                  : hovered
                  ? AppColors.cream.withValues(alpha: 0.06)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: active ? AppColors.pineLine : Colors.transparent,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (active) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.amber,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Expanded(
                      child: Text(
                        record.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(
                          size: 12.8,
                          weight: active ? FontWeight.w700 : FontWeight.w600,
                          color: active
                              ? AppColors.cream
                              : AppColors.cream.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                    if ((hovered || active) &&
                        onContinueRecording != null &&
                        enabled)
                      Tooltip(
                        message: '继续录制这场会议',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onContinueRecording,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.mic_rounded,
                              size: 14,
                              color: hovered
                                  ? AppColors.mint
                                  : AppColors.creamMuted,
                            ),
                          ),
                        ),
                      ),
                    if (hovered || active)
                      Tooltip(
                        message: '删除会议',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: enabled ? onDelete : null,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: hovered
                                  ? AppColors.cream
                                  : AppColors.creamMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Padding(
                  padding: EdgeInsets.only(left: active ? 13 : 0),
                  child: Row(
                    children: [
                      if (record.hasAudio) ...[
                        const Icon(
                          Icons.graphic_eq_rounded,
                          size: 11,
                          color: AppColors.mint,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${formatDuration(record.duration)} · ${shortDateLabel(record.createdAt)} · $simpleLang',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            size: 10.2,
                            color: AppColors.creamMuted,
                            features: kTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
