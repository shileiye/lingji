import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

/// Full list of every saved meeting with search, open, continue and delete.
Future<void> showAllMeetingsDialog(
  BuildContext context,
  MeetingController controller, {
  required ValueChanged<MeetingRecord> onDelete,
  required ValueChanged<MeetingRecord> onContinueRecording,
  VoidCallback? onAfterAction,
}) =>
    showDialog<void>(
      context: context,
      barrierColor: AppColors.ink.withValues(alpha: 0.45),
      builder: (_) => _AllMeetingsDialog(
        controller: controller,
        onDelete: onDelete,
        onContinueRecording: onContinueRecording,
        onAfterAction: onAfterAction,
      ),
    );

class _AllMeetingsDialog extends StatefulWidget {
  const _AllMeetingsDialog({
    required this.controller,
    required this.onDelete,
    required this.onContinueRecording,
    this.onAfterAction,
  });

  final MeetingController controller;
  final ValueChanged<MeetingRecord> onDelete;
  final ValueChanged<MeetingRecord> onContinueRecording;
  final VoidCallback? onAfterAction;

  @override
  State<_AllMeetingsDialog> createState() => _AllMeetingsDialogState();
}

class _AllMeetingsDialogState extends State<_AllMeetingsDialog> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final q = _query.trim().toLowerCase();
    final all = c.history;
    final shown = q.isEmpty
        ? all
        : all
            .where(
              (m) =>
                  m.title.toLowerCase().contains(q) ||
                  m.plainText.toLowerCase().contains(q),
            )
            .toList(growable: false);
    final busy = c.busy;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
          decoration: BoxDecoration(
            color: AppColors.paper,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.line),
            boxShadow: [
              BoxShadow(
                color: AppColors.ink.withValues(alpha: 0.24),
                blurRadius: 46,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.folder_open_rounded,
                    size: 20,
                    color: AppColors.accent,
                  ),
                  const SizedBox(width: 9),
                  Text(
                    '全部会议',
                    style: serif(size: 20, weight: FontWeight.w700),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${all.length}',
                      style: sans(
                        size: 11,
                        color: AppColors.accentDeep,
                        weight: FontWeight.w700,
                        features: kTabular,
                      ),
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      '关闭',
                      style: sans(size: 12.5, color: AppColors.inkSoft),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '每场会议在开始录制时即保存，音频与文稿会持续增量写入本地；可在此打开、续录或删除任意会议。',
                style: sans(size: 11.2, color: AppColors.inkMuted, height: 1.45),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                enabled: !busy,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: '搜索标题或转写内容…',
                  hintStyle: sans(size: 12.5, color: AppColors.inkFaint),
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.accent),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: shown.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                            all.isEmpty ? '还没有保存的会议' : '没有匹配的会议',
                            style: sans(size: 13, color: AppColors.inkMuted),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final m = shown[index];
                          return _AllMeetingRow(
                            record: m,
                            active: c.currentMeetingId == m.id,
                            enabled: !busy,
                            onOpen: () async {
                              await c.loadMeeting(m);
                              widget.onAfterAction?.call();
                              if (context.mounted) Navigator.of(context).pop();
                            },
                            onContinue: m.hasAudio
                                ? () {
                                    Navigator.of(context).pop();
                                    Future<void>.microtask(
                                      () => widget.onContinueRecording(m),
                                    );
                                  }
                                : null,
                            onDelete: () {
                              Navigator.of(context).pop();
                              Future<void>.microtask(() => widget.onDelete(m));
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AllMeetingRow extends StatelessWidget {
  const _AllMeetingRow({
    required this.record,
    required this.active,
    required this.enabled,
    required this.onOpen,
    required this.onContinue,
    required this.onDelete,
  });

  final MeetingRecord record;
  final bool active;
  final bool enabled;
  final VoidCallback onOpen;
  final VoidCallback? onContinue;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onOpen : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
        decoration: BoxDecoration(
          color: active ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: active ? AppColors.accent.withValues(alpha: 0.4) : AppColors.line,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sans(
                      size: 13.2,
                      weight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (record.hasAudio) ...[
                        const Icon(
                          Icons.graphic_eq_rounded,
                          size: 12,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${formatDuration(record.duration)} · ${shortDateLabel(record.createdAt)} · ${record.charCount} 字',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            size: 10.6,
                            color: AppColors.inkMuted,
                            features: kTabular,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (onContinue != null && enabled)
              IconButton(
                tooltip: '继续录制这场会议',
                icon: const Icon(Icons.mic_rounded, size: 17),
                color: AppColors.accentDeep,
                onPressed: onContinue,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
              ),
            if (enabled)
              IconButton(
                tooltip: '删除会议',
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                color: AppColors.inkMuted,
                onPressed: onDelete,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
