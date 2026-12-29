import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../services/export_service.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

/// Export sheet for DOCX / Markdown / TXT / lyrics-embedded MP3.
Future<void> showExportDialog(BuildContext context, MeetingController c) =>
    showDialog<void>(
      context: context,
      barrierColor: AppColors.ink.withValues(alpha: 0.42),
      builder: (_) => _ExportDialog(controller: c),
    );

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.controller});

  final MeetingController controller;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  bool _timestamps = true;
  bool _meta = true;
  bool _busy = false;
  ExportDestination _destination = ExportDestination.picker;
  String _folderLabel = '正在读取导出目录…';

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFolder());
  }

  Future<void> _loadFolder() async {
    final dir = await ExportService.defaultExportDirectory();
    if (mounted) setState(() => _folderLabel = dir);
  }

  Future<void> _run(Future<bool> Function() action, String label) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ok = await action();
      if (!mounted) return;
      final savedPath = _destination == ExportDestination.appFolder
          ? c.nativeBridge?.lastExportPath
          : null;
      Navigator.of(context).pop();
      c.announce(
        ok
            ? (savedPath != null
                ? '已导出 $label 到 $savedPath'
                : '已导出 $label')
            : '导出未完成，请检查存储权限',
        kind: ok ? NoticeKind.success : NoticeKind.warning,
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      var msg = e.toString().trim();
      while (true) {
        if (msg.startsWith('Exception: ')) {
          msg = msg.substring(11).trimLeft();
        } else if (msg.startsWith('Error: ')) {
          msg = msg.substring(7).trimLeft();
        } else {
          break;
        }
      }
      c.announce('导出失败：$msg', kind: NoticeKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canMp3 = c.audioAvailable && c.words.isNotEmpty;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: (MediaQuery.sizeOf(context).height - 48).clamp(360.0, 760.0),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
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
          child: SingleChildScrollView(
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导出会议', style: serif(size: 21, weight: FontWeight.w700)),
              const SizedBox(height: 5),
              Text(
                '文稿与音频均携带同一份时间轴；MP3 内嵌 ID3v2.4 同步歌词，可在支持 SYLT 的播放器中逐行滚动。',
                style: sans(size: 11.8, color: AppColors.inkSoft, height: 1.55),
              ),
              const SizedBox(height: 16),
              _OptionTile(
                icon: Icons.description_outlined,
                title: 'Word 文档',
                subtitle: 'DOCX · 标题、元信息、逐行时间码与正文',
                enabled: c.words.isNotEmpty && !_busy,
                onTap: () => _run(
                  () => c.exportDocument(
                    'docx',
                    includeTimestamps: _timestamps,
                    includeMeta: _meta,
                    destination: _destination,
                  ),
                  'Word 文档 (.docx)',
                ),
              ),
              const SizedBox(height: 8),
              _OptionTile(
                icon: Icons.article_outlined,
                title: 'Markdown',
                subtitle: 'MD · 适合笔记系统与版本管理',
                enabled: c.words.isNotEmpty && !_busy,
                onTap: () => _run(
                  () => c.exportDocument(
                    'md',
                    includeTimestamps: _timestamps,
                    includeMeta: _meta,
                    destination: _destination,
                  ),
                  'Markdown (.md)',
                ),
              ),
              const SizedBox(height: 8),
              _OptionTile(
                icon: Icons.text_snippet_outlined,
                title: '纯文本',
                subtitle: 'TXT · 通用文稿',
                enabled: c.words.isNotEmpty && !_busy,
                onTap: () => _run(
                  () => c.exportDocument(
                    'txt',
                    includeTimestamps: _timestamps,
                    includeMeta: _meta,
                    destination: _destination,
                  ),
                  '纯文本 (.txt)',
                ),
              ),
              const SizedBox(height: 8),
              _OptionTile(
                icon: Icons.audiotrack_rounded,
                title: '嵌入歌词的 MP3',
                subtitle: canMp3
                    ? '原始录音重编码 · ID3v2.4 SYLT 逐行同步 + USLT 全文'
                    : '需要先录制或导入音频',
                highlight: true,
                enabled: canMp3 && !_busy,
                onTap: () => _run(
                  () => c.exportLyricsMp3(destination: _destination),
                  '歌词 MP3 (.mp3)',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '保存位置',
                style: sans(
                  size: 11.5,
                  weight: FontWeight.w700,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 7),
              _DestinationOption(
                title: '自选保存路径',
                subtitle: '打开系统文件对话框，自行选择目录与文件名',
                selected: _destination == ExportDestination.picker,
                enabled: !_busy,
                onTap: () => setState(
                  () => _destination = ExportDestination.picker,
                ),
              ),
              const SizedBox(height: 6),
              _DestinationOption(
                title: '默认导出目录',
                subtitle: _folderLabel,
                selected: _destination == ExportDestination.appFolder,
                enabled: !_busy,
                onTap: () => setState(
                  () => _destination = ExportDestination.appFolder,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _CheckOption(
                    label: '时间戳',
                    value: _timestamps,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _timestamps = v),
                  ),
                  const SizedBox(width: 18),
                  _CheckOption(
                    label: '会议信息',
                    value: _meta,
                    onChanged: _busy ? null : (v) => setState(() => _meta = v),
                  ),
                  const Spacer(),
                  if (_busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: Text(
                      '关闭',
                      style: sans(size: 12.5, color: AppColors.inkSoft),
                    ),
                  ),
                ],
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
          decoration: BoxDecoration(
            color: highlight
                ? AppColors.accentSoft.withValues(alpha: enabled ? 0.72 : 0.32)
                : Colors.white.withValues(
                    alpha: enabled ? (hovered ? 0.95 : 0.7) : 0.35,
                  ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: highlight
                  ? AppColors.accent.withValues(alpha: 0.38)
                  : AppColors.line,
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: enabled
                    ? (highlight ? AppColors.accentDeep : AppColors.inkSoft)
                    : AppColors.inkFaint,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: sans(
                        size: 13.6,
                        weight: FontWeight.w600,
                        color: enabled ? AppColors.ink : AppColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: sans(
                        size: 10.8,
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
                color: enabled ? AppColors.inkMuted : AppColors.inkFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DestinationOption extends StatelessWidget {
  const _DestinationOption({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: enabled ? onTap : null,
    child: Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: selected
            ? AppColors.accentSoft.withValues(alpha: 0.65)
            : Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: selected ? AppColors.accent : AppColors.line,
        ),
      ),
      child: Row(
        children: [
          Icon(
            selected
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 16,
            color: selected ? AppColors.accentDeep : AppColors.inkMuted,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: sans(
                    size: 12.4,
                    weight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: sans(size: 10.3, color: AppColors.inkMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _CheckOption extends StatelessWidget {
  const _CheckOption({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            color: value ? AppColors.accent : AppColors.surface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: value ? AppColors.accent : AppColors.lineStrong,
            ),
          ),
          child: value
              ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
              : null,
        ),
        const SizedBox(width: 6),
        Text(label, style: sans(size: 11.8, color: AppColors.inkSoft)),
      ],
    ),
  );
}
