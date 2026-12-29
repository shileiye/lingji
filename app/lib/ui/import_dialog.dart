import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

/// Asks the user whether to import embedded MP3 lyrics directly or re-run ASR.
Future<ImportChoice?> showImportLyricsDialog(
  BuildContext context, {
  required ImportLyricsInfo info,
}) {
  return showDialog<ImportChoice>(
    context: context,
    barrierColor: AppColors.ink.withValues(alpha: 0.42),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.line),
            boxShadow: [
              BoxShadow(
                color: AppColors.ink.withValues(alpha: 0.2),
                blurRadius: 44,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.lyrics_outlined,
                      size: 19,
                      color: AppColors.accentDeep,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '发现内嵌歌词',
                          style: serif(
                            size: 19,
                            weight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${info.fileName} · ${info.lineCount} 行 · ${formatDuration(info.duration)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(size: 11, color: AppColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                info.title != null && info.title!.trim().isNotEmpty
                    ? '这首音频带有内嵌歌词（标题「${info.title!.trim()}」）。可以直接导入歌词并保留时间轴，也可以重新识别语音中的文本。导入后仍可随时点击主控条上的「重新识别」按钮重新转写。'
                    : '这首音频带有内嵌歌词（SYLT / USLT）。可以直接导入歌词并保留时间轴，也可以重新识别语音中的文本。导入后仍可随时点击主控条上的「重新识别」按钮重新转写。',
                style: sans(
                  size: 12,
                  color: AppColors.inkSoft,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 16),
              _ImportChoiceTile(
                icon: Icons.queue_music_rounded,
                title: '直接导入内嵌歌词',
                subtitle: '秒速完成，保留原歌词与同步时间轴',
                primary: true,
                onTap: () => Navigator.of(ctx).pop(ImportChoice.lyrics),
              ),
              const SizedBox(height: 8),
              _ImportChoiceTile(
                icon: Icons.graphic_eq_rounded,
                title: '重新识别语音中的文本',
                subtitle: '忽略歌词，用本地模型重新听写音频',
                onTap: () => Navigator.of(ctx).pop(ImportChoice.asr),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    '取消导入',
                    style: sans(size: 12.2, color: AppColors.inkSoft),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ImportChoiceTile extends StatelessWidget {
  const _ImportChoiceTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          decoration: BoxDecoration(
            color: primary
                ? AppColors.accentSoft.withValues(alpha: hovered ? 0.95 : 0.72)
                : Colors.white.withValues(alpha: hovered ? 0.95 : 0.68),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: primary
                  ? AppColors.accent.withValues(alpha: 0.45)
                  : AppColors.line,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: primary ? AppColors.accentDeep : AppColors.inkSoft,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: sans(
                        size: 13.2,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: sans(
                        size: 10.6,
                        color: AppColors.inkMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: primary ? AppColors.accentDeep : AppColors.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
