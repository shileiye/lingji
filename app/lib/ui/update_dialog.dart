import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

enum _UpdateStage { idle, probing, downloading, ready, failed }

/// Shows release notes, benchmarks domestic mirrors, downloads and installs the APK.
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateInfo info,
  required UpdateService service,
  bool? canInstall,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: AppColors.ink.withValues(alpha: 0.46),
    builder: (_) => _UpdateDialog(
      info: info,
      service: service,
      canInstall: canInstall ?? Platform.isAndroid,
    ),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.info,
    required this.service,
    required this.canInstall,
  });

  final UpdateInfo info;
  final UpdateService service;
  final bool canInstall;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  _UpdateStage _stage = _UpdateStage.idle;
  List<MirrorCandidate> _candidates = const [];
  String? _status;
  String? _error;
  int _received = 0;
  int _total = 0;
  double _speed = 0;
  String _routeName = '';
  String? _downloadedPath;
  bool _busy = false;

  UpdateInfo get info => widget.info;

  @override
  void dispose() {
    widget.service.close();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _stage = _UpdateStage.probing;
      _status = '正在测速，选择最快下载线路…';
      _error = null;
      _candidates = const [];
    });
    try {
      final ranked = await widget.service.probeMirrors(info.apkUrl);
      final usable = ranked.where((c) => c.error == null).toList();
      if (usable.isEmpty) {
        throw const HttpException('所有加速线路均不可用，请检查网络后重试');
      }
      if (!mounted) return;
      setState(() {
        _candidates = ranked;
        _stage = _UpdateStage.downloading;
        _status = '最快线路：${usable.first.route.name}（${usable.first.speedLabel}）';
      });
      final path = await widget.service.downloadApk(
        info,
        ranked,
        onProgress: (received, total, route, speed) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
            _routeName = route;
            _speed = speed;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloadedPath = path;
        _stage = _UpdateStage.ready;
        _status = '下载完成，可以安装升级';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.failed;
        _error = '$e';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _install() async {
    final path = _downloadedPath;
    if (path == null || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.service.installApk(path);
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _stage = _UpdateStage.failed;
          _error = '$e';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : 0.0;
    final mb = _received / 1024 / 1024;
    final totalMb = _total / 1024 / 1024;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        width: 440,
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height * 0.86).clamp(320.0, 720.0),
        ),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.line),
          boxShadow: [
            BoxShadow(
              color: AppColors.ink.withValues(alpha: 0.22),
              blurRadius: 48,
              offset: const Offset(0, 20),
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
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.system_update_rounded,
                    size: 20,
                    color: AppColors.accentDeep,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '发现新版本 ${info.version}',
                        style: serif(
                          size: 20,
                          weight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        info.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sans(size: 11.5, color: AppColors.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: AppColors.line),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    info.body.trim().isEmpty ? '暂无更新说明' : info.body.trim(),
                    style: sans(size: 12.5, color: AppColors.inkSoft, height: 1.65),
                  ),
                ),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Text(
                _status!,
                style: sans(
                  size: 12,
                  weight: FontWeight.w600,
                  color: AppColors.inkSoft,
                ),
              ),
            ],
            if (_stage == _UpdateStage.probing)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(minHeight: 3),
              ),
            if (_stage == _UpdateStage.downloading) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: AppColors.line,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(AppColors.accent),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${mb.toStringAsFixed(1)} / ${totalMb.toStringAsFixed(1)} MB · '
                '${_routeName.isEmpty ? '' : '$_routeName '}'
                '${_speed > 0 ? '${(_speed / 1024 / 1024).toStringAsFixed(1)} MB/s' : ''}',
                style: sans(
                  size: 10.5,
                  color: AppColors.inkMuted,
                  features: kTabular,
                ),
              ),
            ],
            if (_candidates.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in _candidates.take(6))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.error == null
                            ? AppColors.successBg
                            : AppColors.paperDeep,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${c.route.name} ${c.speedLabel}',
                        style: sans(
                          size: 10,
                          color: c.error == null
                              ? AppColors.inkSoft
                              : AppColors.inkMuted,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: sans(size: 11.5, color: AppColors.accentDeep),
              ),
            ],
            if (!widget.canInstall) ...[
              const SizedBox(height: 10),
              Text(
                '当前平台未开放自动安装，请前往 GitHub Releases 手动下载：\n'
                '${UpdateService.repo}/releases/tag/${info.tag}',
                style: sans(size: 11, color: AppColors.inkMuted),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _ActionButton(
                  label: '稍后再说',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 10),
                if (widget.canInstall)
                  _ActionButton(
                    label: _stage == _UpdateStage.ready
                        ? '安装升级'
                        : (_stage == _UpdateStage.downloading
                            ? '下载中…'
                            : '立即更新'),
                    primary: true,
                    onTap: _busy
                        ? () {}
                        : (_stage == _UpdateStage.ready ? _install : _start),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: primary
                ? (hovered ? AppColors.accentDeep : AppColors.accent)
                : (hovered ? AppColors.paperDeep : AppColors.paper),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: primary ? Colors.transparent : AppColors.line,
            ),
          ),
          child: Text(
            label,
            style: sans(
              size: 12.5,
              weight: FontWeight.w600,
              color: primary ? AppColors.cream : AppColors.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}
