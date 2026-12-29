import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'control_dock.dart';
import 'home_states.dart';
import 'inspector.dart';
import 'export_dialog.dart';
import 'import_dialog.dart';
import 'lyrics_view.dart';
import 'meetings_view.dart';
import 'model_library.dart';
import 'transcript_view.dart';
import 'sidebar.dart';
import 'splash_view.dart';
import 'update_dialog.dart';
import 'widgets.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller, this.updateService});

  final MeetingController controller;

  /// When provided (production), the app automatically checks for new releases.
  final UpdateService? updateService;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  UpdateInfo? _availableUpdate;
  bool _autoChecked = false;
  bool _checkingUpdate = false;
  late final ImportLyricsPrompt _importPrompt = _promptImportLyrics;

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.importLyricsPrompt = _importPrompt;
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.importLyricsPrompt = null;
      widget.controller.importLyricsPrompt = _importPrompt;
    }
  }

  @override
  void dispose() {
    if (identical(c.importLyricsPrompt, _importPrompt)) {
      c.importLyricsPrompt = null;
    }
    super.dispose();
  }

  Future<ImportChoice?> _promptImportLyrics(ImportLyricsInfo info) async {
    if (!mounted) return ImportChoice.lyrics;
    return showImportLyricsDialog(context, info: info);
  }

  void _scheduleAutoUpdateCheck() {
    if (_autoChecked || widget.updateService == null) return;
    _autoChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_autoCheckUpdate());
    });
  }

  Future<void> _autoCheckUpdate() async {
    final svc = widget.updateService;
    if (svc == null) return;
    try {
      final info = await svc.checkForUpdate();
      if (!mounted || info == null) return;
      setState(() => _availableUpdate = info);
      if (Platform.isAndroid) {
        await showUpdateDialog(
          context,
          info: info,
          service: svc,
          canInstall: true,
        );
      }
    } catch (_) {
      // Silent on startup: offline usage must never be interrupted.
    }
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    _checkingUpdate = true;
    final owned = widget.updateService == null;
    final svc = widget.updateService ?? UpdateService();
    // Immediate visual feedback: the network check can take a few seconds.
    c.announce('正在检查更新…', kind: NoticeKind.info);
    try {
      final info = await svc.checkForUpdate();
      if (!mounted) return;
      if (info == null) {
        final v = await svc.resolvedVersion();
        if (!mounted) return;
        c.announce('当前已是最新版本（$v）', kind: NoticeKind.success);
        return;
      }
      setState(() => _availableUpdate = info);
      c.announce(
        '发现新版本 ${info.version}，可立即升级',
        kind: NoticeKind.success,
      );
      await showUpdateDialog(
        context,
        info: info,
        service: svc,
        canInstall: Platform.isAndroid,
      );
    } catch (e) {
      if (!mounted) return;
      var msg = e.toString().trim();
      while (msg.startsWith('Exception: ') || msg.startsWith('Error: ')) {
        msg = msg.startsWith('Exception: ')
            ? msg.substring(11).trimLeft()
            : msg.substring(7).trimLeft();
      }
      final known = _availableUpdate;
      if (known != null) {
        c.announce('检查更新失败（$msg），显示上次发现的 ${known.version}', kind: NoticeKind.warning);
        await showUpdateDialog(
          context,
          info: known,
          service: svc,
          canInstall: Platform.isAndroid,
        );
      } else {
        c.announce('检查更新失败：$msg', kind: NoticeKind.warning);
      }
    } finally {
      _checkingUpdate = false;
      if (owned) svc.close();
    }
  }

  void _openLibrary() {
    showModelLibrary(context, c);
  }

  void _openAllMeetings() {
    showAllMeetingsDialog(
      context,
      c,
      onDelete: _confirmDelete,
      onContinueRecording: _continueRecording,
      onAfterAction: () => Navigator.of(context).maybePop(),
    );
  }

  void _openInspectorSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppColors.ink.withValues(alpha: 0.4),
      builder: (ctx) {
        final h = (MediaQuery.sizeOf(ctx).height * 0.82).clamp(360.0, 760.0);
        return Container(
          height: h,
          decoration: const BoxDecoration(
            color: AppColors.paper,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.lineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: c,
                  builder: (_, _) => InspectorPanel(
                    controller: c,
                    onOpenLibrary: () {
                      Navigator.of(ctx).pop();
                      Future<void>.microtask(_openLibrary);
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _continueRecording(MeetingRecord m) async {
    await c.continueRecording(record: m);
  }

  Future<void> _confirmDelete(MeetingRecord m) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: AppColors.ink.withValues(alpha: 0.42),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        child: Container(
          width: 390,
          padding: const EdgeInsets.all(24),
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
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppColors.accentDeep,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '删除这段会议记录？',
                style: serif(
                  size: 20,
                  weight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '「${m.title}」的文字和音频会从这台设备移除，无法恢复。',
                style: sans(size: 12.5, color: AppColors.inkSoft, height: 1.65),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogButton(
                    label: '取消',
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: 10),
                  _DialogButton(
                    label: '删除',
                    primary: true,
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      await c.deleteMeeting(m.id);
    }
  }

  Future<void> _copyTranscript() async {
    if (c.words.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: c.plainText));
      c.announce('已复制全文到剪贴板', kind: NoticeKind.success);
    } catch (e) {
      c.announce('复制失败：$e', kind: NoticeKind.warning);
    }
  }

  Future<void> _export() async {
    await showExportDialog(context, c);
  }

  @override
  Widget build(BuildContext context) {
    if (c.phase != EnginePhase.ready) return SplashView(controller: c);
    _scheduleAutoUpdateCheck();
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final showSidebar = w >= 920;
        final showInspector = w >= 1240;
        final compact = w < 720;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          child: Scaffold(
            key: _scaffoldKey,
            backgroundColor: AppColors.paper,
            drawer: showSidebar
                ? null
                : Drawer(
                    width: 282,
                    backgroundColor: AppColors.pine,
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: SystemUiOverlayStyle.light.copyWith(
                        statusBarColor: Colors.transparent,
                      ),
                      child: Builder(
                        builder: (ctx) => Sidebar(
                          controller: c,
                          onCheckUpdate: _checkUpdate,
                          onOpenAllMeetings: () {
                            Navigator.of(ctx).pop();
                            Future<void>.microtask(_openAllMeetings);
                          },
                          hasUpdate: _availableUpdate != null,
                          onOpenLibrary: () {
                            Navigator.of(ctx).pop();
                            Future<void>.microtask(_openLibrary);
                          },
                          onDelete: (m) {
                            Navigator.of(ctx).pop();
                            Future<void>.microtask(() => _confirmDelete(m));
                          },
                          onContinueRecording: (m) {
                            Navigator.of(ctx).pop();
                            Future<void>.microtask(() => _continueRecording(m));
                          },
                          onAfterAction: () => Navigator.of(ctx).maybePop(),
                        ),
                      ),
                    ),
                  ),
            body: Row(
              children: [
                if (showSidebar)
                  SizedBox(
                    width: 258,
                    child: Sidebar(
                      controller: c,
                      onCheckUpdate: _checkUpdate,
                      hasUpdate: _availableUpdate != null,
                      onOpenLibrary: _openLibrary,
                      onOpenAllMeetings: _openAllMeetings,
                      onDelete: _confirmDelete,
                      onContinueRecording: _continueRecording,
                    ),
                  ),
                Expanded(
                  child: _MainColumn(
                    controller: c,
                    compact: compact,
                    showMenu: !showSidebar,
                    onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                    showInspector: showInspector,
                    onOpenInspector: _openInspectorSheet,
                    onOpenLibrary: _openLibrary,
                    onCopy: _copyTranscript,
                    onExport: _export,
                    onExportAudio: () => unawaited(c.exportAudio()),
                    onCheckUpdate: _checkUpdate,
                    hasUpdate: _availableUpdate != null,
                  ),
                ),
                if (showInspector)
                  SizedBox(
                    width: 316,
                    child: SafeArea(
                      top: true,
                      bottom: true,
                      left: false,
                      right: false,
                      child: InspectorPanel(
                        controller: c,
                        onOpenLibrary: _openLibrary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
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

class _MainColumn extends StatelessWidget {
  const _MainColumn({
    required this.controller,
    required this.compact,
    required this.showMenu,
    required this.onMenu,
    required this.showInspector,
    required this.onOpenInspector,
    required this.onOpenLibrary,
    required this.onCopy,
    required this.onExport,
    required this.onExportAudio,
    required this.onCheckUpdate,
    required this.hasUpdate,
  });

  final MeetingController controller;
  final bool compact;
  final bool showMenu;
  final VoidCallback onMenu;
  final bool showInspector;
  final VoidCallback onOpenInspector;
  final VoidCallback onOpenLibrary;
  final VoidCallback onCopy;
  final VoidCallback onExport;
  final VoidCallback onExportAudio;
  final VoidCallback onCheckUpdate;
  final bool hasUpdate;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final hpad = compact ? 14.0 : 30.0;

    Widget body = ValueListenableBuilder<ViewMode>(
      valueListenable: c.viewModeNotifier,
      builder: (_, mode, _) {
        if (c.mode == MeetingMode.empty) {
          return EmptyState(
            controller: c,
            onOpenLibrary: onOpenLibrary,
            compact: compact,
          );
        } else if (c.recording && c.lines.isEmpty) {
          return ListeningStage(controller: c);
        } else if (c.transcribing && c.lines.isEmpty) {
          return DecodingStage(controller: c);
        } else if (c.lines.isEmpty) {
          return NoSpeechStage(controller: c);
        } else if (mode == ViewMode.transcript) {
          return TranscriptView(
            controller: c,
            horizontalPadding: compact ? 10 : 28,
            compact: compact,
          );
        }
        return LyricsView(
          controller: c,
          horizontalPadding: compact ? 6 : 18,
          compact: compact,
        );
      },
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF7F4EC), AppColors.paper, Color(0xFFF0ECE1)],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      // Android 15+ draws edge-to-edge: keep the gradient behind the bars but inset content.
      child: SafeArea(
        top: true,
        bottom: true,
        left: false,
        right: false,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hpad, compact ? 14 : 22, hpad, 0),
              child: _TopBar(
                controller: c,
                compact: compact,
                showMenu: showMenu,
                showInspector: showInspector,
                onMenu: onMenu,
                onOpenInspector: onOpenInspector,
                onOpenLibrary: onOpenLibrary,
                onCopy: onCopy,
                onExport: onExport,
                onExportAudio: onExportAudio,
                onCheckUpdate: onCheckUpdate,
                hasUpdate: hasUpdate,
              ),
            ),
            if (c.notice != null)
              Padding(
                padding: EdgeInsets.fromLTRB(hpad, 12, hpad, 0),
                child: _NoticeBanner(controller: c),
              ),
            Expanded(child: body),
            Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 26,
                4,
                compact ? 10 : 26,
                compact ? 12 : 18,
              ),
              child: ControlDock(controller: c, compact: compact),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatefulWidget {
  const _TopBar({
    required this.controller,
    required this.compact,
    required this.showMenu,
    required this.showInspector,
    required this.onMenu,
    required this.onOpenInspector,
    required this.onOpenLibrary,
    required this.onCopy,
    required this.onExport,
    required this.onExportAudio,
    required this.onCheckUpdate,
    required this.hasUpdate,
  });

  final MeetingController controller;
  final bool compact;
  final bool showMenu;
  final bool showInspector;
  final VoidCallback onMenu;
  final VoidCallback onOpenInspector;
  final VoidCallback onOpenLibrary;
  final VoidCallback onCopy;
  final VoidCallback onExport;
  final VoidCallback onExportAudio;
  final VoidCallback onCheckUpdate;
  final bool hasUpdate;

  @override
  State<_TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<_TopBar> {
  late final TextEditingController _titleCtrl;
  late final FocusNode _focus;
  String? _lastId;
  String? _lastTitle;

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: c.title);
    _focus = FocusNode()..addListener(_onFocusChanged);
    _lastId = c.currentMeetingId;
    _lastTitle = c.title;
  }

  @override
  void didUpdateWidget(covariant _TopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final idChanged = _lastId != c.currentMeetingId;
    final externalChanged = _lastTitle != c.title && _titleCtrl.text != c.title;
    if (idChanged || (externalChanged && !_focus.hasFocus)) {
      _titleCtrl.value = TextEditingValue(
        text: c.title,
        selection: TextSelection.collapsed(offset: c.title.length),
      );
    }
    _lastId = c.currentMeetingId;
    _lastTitle = c.title;
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMeeting = c.mode != MeetingMode.empty;
    final canImport = !c.busy;
    final chars = c.charCount;
    final statusColor = c.recording
        ? AppColors.accent
        : (c.processing || c.transcribing)
        ? AppColors.amber
        : (c.mode == MeetingMode.ready ? AppColors.mint : AppColors.inkFaint);
    final titleSize = widget.compact ? 23.0 : 27.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showMenu) ...[
          SoftIconButton(
            icon: Icons.menu_rounded,
            tooltip: '会议列表',
            onTap: widget.onMenu,
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!hasMeeting)
                Text(
                  '会议记录',
                  style: serif(
                    size: titleSize,
                    weight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.25,
                  ),
                )
              else
                Container(
                  constraints: BoxConstraints(
                    maxWidth: widget.compact ? double.infinity : 640,
                  ),
                  padding: const EdgeInsets.only(bottom: 2),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: _focus.hasFocus
                            ? AppColors.accent
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: TextField(
                    controller: _titleCtrl,
                    focusNode: _focus,
                    maxLines: 1,
                    style: serif(
                      size: titleSize,
                      weight: FontWeight.w700,
                      color: AppColors.ink,
                      height: 1.25,
                    ),
                    cursorColor: AppColors.accent,
                    onChanged: c.updateTitle,
                    onSubmitted: (_) => _focus.unfocus(),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: '未命名会议',
                      hintStyle: serif(
                        size: titleSize,
                        weight: FontWeight.w700,
                        color: AppColors.inkFaint,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          c.statusLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: sans(
                            size: 12,
                            weight: FontWeight.w500,
                            color: AppColors.inkSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (hasMeeting)
                    Text(
                      '· ${formatDuration(c.duration > 0.05 ? c.duration : c.position)}',
                      style: sans(
                        size: 12,
                        color: AppColors.inkMuted,
                        features: kTabular,
                      ),
                    ),
                  if (chars > 0)
                    Text(
                      '· $chars 字',
                      style: sans(
                        size: 12,
                        color: AppColors.inkMuted,
                        features: kTabular,
                      ),
                    ),
                  _LangChipButton(controller: c, onTap: widget.onOpenLibrary),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!widget.compact) ...[
              _ImportButton(
                enabled: canImport,
                onTap: () => unawaited(c.importAudio()),
              ),
              const SizedBox(width: 4),
            ] else
              SoftIconButton(
                icon: Icons.upload_file_rounded,
                tooltip: '导入音频或视频',
                onTap: canImport ? () => unawaited(c.importAudio()) : null,
              ),
            SoftIconButton(
              icon: Icons.content_copy_rounded,
              tooltip: '复制全文',
              onTap: c.words.isEmpty ? null : widget.onCopy,
            ),
            if (c.lines.isNotEmpty && !widget.compact)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ValueListenableBuilder<ViewMode>(
                  valueListenable: c.viewModeNotifier,
                  builder: (_, _, _) => _ViewToggle(controller: c),
                ),
              ),
            SoftIconButton(
              icon: Icons.ios_share_rounded,
              tooltip: '导出文档与歌词 MP3',
              onTap: c.words.isEmpty ? null : widget.onExport,
            ),
            if (!widget.showInspector)
              SoftIconButton(
                icon: Icons.tune_rounded,
                tooltip: '语言与模型面板',
                onTap: widget.onOpenInspector,
              ),
            Stack(
              children: [
                SoftIconButton(
                  icon: widget.hasUpdate
                      ? Icons.upgrade_rounded
                      : Icons.system_update_alt_rounded,
                  tooltip: widget.hasUpdate ? '有新版本，点击升级' : '检查更新',
                  onTap: widget.onCheckUpdate,
                ),
                if (widget.hasUpdate)
                  const Positioned(
                    top: 6,
                    right: 6,
                    child: IgnorePointer(
                      child: CircleAvatar(
                        radius: 3.5,
                        backgroundColor: AppColors.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _LangChipButton extends StatelessWidget {
  const _LangChipButton({required this.controller, required this.onTap});

  final MeetingController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pending = c.pendingModel != null;
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: (pending ? AppColors.paperDeep : AppColors.amberSoft)
                .withValues(alpha: hovered ? 0.96 : 0.72),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: pending
                  ? AppColors.lineStrong
                  : AppColors.amber.withValues(alpha: hovered ? 0.85 : 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pending)
                const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: AppColors.accent,
                  ),
                )
              else
                Icon(
                  c.autoDetect
                      ? Icons.auto_awesome_rounded
                      : Icons.touch_app_rounded,
                  size: 12,
                  color: AppColors.accent,
                ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  pending
                      ? '正在切换到 ${langDisplay(c.pendingLang)}…'
                      : '${c.autoDetect ? '自动识别' : '手动'} · ${c.displayLangLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: pending ? AppColors.inkSoft : AppColors.amberInk,
                  ),
                ),
              ),
              if (!pending) ...[
                const SizedBox(width: 3),
                Icon(
                  Icons.expand_more_rounded,
                  size: 13,
                  color: AppColors.amberInk.withValues(alpha: 0.7),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ImportButton extends StatelessWidget {
  const _ImportButton({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '导入音频或视频文件，转写后同样支持歌词联动回放',
      child: HoverBuilder(
        enabled: enabled,
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 150),
            opacity: enabled ? 1 : 0.42,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: hovered
                    ? AppColors.paperDeep
                    : AppColors.surface.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hovered ? AppColors.inkMuted : AppColors.lineStrong,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.upload_file_rounded,
                    size: 16,
                    color: AppColors.inkSoft,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '导入音频',
                    style: sans(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: AppColors.inkSoft,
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

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final kind = c.noticeKind;
    late final Color bg;
    late final Color border;
    late final Color fg;
    IconData? icon;
    var spinner = false;
    switch (kind) {
      case NoticeKind.loading:
        bg = AppColors.surface;
        border = AppColors.lineStrong;
        fg = AppColors.inkSoft;
        spinner = true;
        break;
      case NoticeKind.success:
        bg = AppColors.successBg;
        border = AppColors.successLine;
        fg = AppColors.successInk;
        icon = Icons.check_circle_rounded;
        break;
      case NoticeKind.warning:
        bg = AppColors.warnBg;
        border = AppColors.warnLine;
        fg = AppColors.amberInk;
        icon = Icons.info_outline_rounded;
        break;
      case NoticeKind.error:
        bg = AppColors.accentSoft;
        border = AppColors.accent.withValues(alpha: 0.35);
        fg = AppColors.accentDeep;
        icon = Icons.error_outline_rounded;
        break;
      case NoticeKind.info:
        bg = AppColors.amberSoft.withValues(alpha: 0.5);
        border = AppColors.amber.withValues(alpha: 0.45);
        fg = AppColors.amberInk;
        icon = Icons.auto_awesome_rounded;
        break;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: spinner
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.accent,
                        ),
                      )
                    : Icon(icon, size: 15, color: fg),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  c.notice ?? '',
                  style: sans(
                    size: 12,
                    weight: FontWeight.w500,
                    color: fg,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: '关闭提示',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: c.dismissNotice,
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: fg.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (kind == NoticeKind.loading) ...[
            const SizedBox(height: 8),
            AppProgressBar(
              value: c.noticeProgress,
              height: 3.5,
              color: AppColors.accent,
              background: border.withValues(alpha: 0.55),
            ),
          ],
        ],
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.paperDeep,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewTab(
            label: '歌词',
            active: c.viewMode == ViewMode.lyrics,
            onTap: () => c.setViewMode(ViewMode.lyrics),
          ),
          _ViewTab(
            label: '纪要',
            active: c.viewMode == ViewMode.transcript,
            onTap: () => c.setViewMode(ViewMode.transcript),
          ),
        ],
      ),
    );
  }
}

class _ViewTab extends StatelessWidget {
  const _ViewTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: active ? AppColors.surface : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        boxShadow: active
            ? [
                BoxShadow(
                  color: AppColors.ink.withValues(alpha: 0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Text(
        label,
        style: sans(
          size: 11.5,
          weight: active ? FontWeight.w600 : FontWeight.w500,
          color: active ? AppColors.ink : AppColors.inkMuted,
        ),
      ),
    ),
  );
}
