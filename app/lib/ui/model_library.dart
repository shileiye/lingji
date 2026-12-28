import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

Future<void> showModelLibrary(
  BuildContext context,
  MeetingController controller,
) {
  return showDialog<void>(
    context: context,
    barrierColor: AppColors.ink.withValues(alpha: 0.46),
    builder: (_) => ModelLibraryDialog(controller: controller),
  );
}

class ModelLibraryDialog extends StatefulWidget {
  const ModelLibraryDialog({super.key, required this.controller});

  final MeetingController controller;

  @override
  State<ModelLibraryDialog> createState() => _ModelLibraryDialogState();
}

class _ModelLibraryDialogState extends State<ModelLibraryDialog> {
  final TextEditingController _search = TextEditingController();
  String _filter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ModelInfo> _filtered(MeetingController c) {
    final q = _search.text.trim().toLowerCase();
    return kModelCatalog
        .where((m) {
          if (_filter == 'loaded' && !c.isModelLoaded(m.file)) return false;
          if (_filter == 'offline' &&
              !(m.bundled ||
                  c.isModelCached(m.file) ||
                  c.isModelLoaded(m.file))) {
            return false;
          }
          if (q.isEmpty) return true;
          if (m.name.toLowerCase().contains(q) ||
              m.nameEn.toLowerCase().contains(q) ||
              m.id.toLowerCase().contains(q)) {
            return true;
          }
          return m.langs.any(
            (l) =>
                l.toLowerCase().contains(q) ||
                langDisplay(l).toLowerCase().contains(q),
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final w = (screen.width - 32).clamp(320.0, 840.0);
    final h = (screen.height * 0.88).clamp(440.0, 790.0);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final list = _filtered(c);
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: w,
            height: h,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: AppColors.line),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.ink.withValues(alpha: 0.25),
                    blurRadius: 60,
                    offset: const Offset(0, 24),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  _header(context),
                  _modeBanner(c),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 12),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        if (box.maxWidth < 560) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _searchField(),
                              const SizedBox(height: 10),
                              _filterChips(),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: _searchField()),
                            const SizedBox(width: 10),
                            _filterChips(),
                          ],
                        );
                      },
                    ),
                  ),
                  Container(height: 1, color: AppColors.line),
                  Expanded(
                    child: list.isEmpty
                        ? _emptyResult()
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                            itemCount: list.length,
                            itemBuilder: (context, i) =>
                                _ModelCard(controller: c, model: list[i]),
                          ),
                  ),
                  Container(
                    width: double.infinity,
                    color: AppColors.paper.withValues(alpha: 0.65),
                    padding: const EdgeInsets.fromLTRB(24, 10, 24, 11),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          size: 13,
                          color: AppColors.inkMuted,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            '模型来自 dkaraush/tinyasr（GPL-3.0-or-later），下载后缓存于浏览器 Cache Storage，离线可用；音频不会离开这台设备。',
                            style: sans(
                              size: 10.5,
                              color: AppColors.inkMuted,
                              height: 1.45,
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
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '语音模型库',
                  style: serif(
                    size: 24,
                    weight: FontWeight.w700,
                    color: AppColors.ink,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${kModelCatalog.length} 个模型 · 覆盖 75 种语言 · 按需下载，热加载无需重启',
                  style: sans(size: 12, color: AppColors.inkMuted),
                ),
              ],
            ),
          ),
          SoftIconButton(
            icon: Icons.close_rounded,
            tooltip: '关闭',
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _modeBanner(MeetingController c) {
    final auto = c.autoDetect;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(
          color: auto ? AppColors.successBg : AppColors.paper,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: auto ? AppColors.successLine : AppColors.line,
          ),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: auto ? AppColors.amberSoft : AppColors.paperDeep,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    auto ? Icons.auto_awesome_rounded : Icons.touch_app_rounded,
                    size: 17,
                    color: auto ? AppColors.accent : AppColors.inkSoft,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auto ? '自动识别语言已开启' : '手动选择模型',
                        style: sans(
                          size: 13,
                          weight: FontWeight.w700,
                          color: auto ? AppColors.successInk : AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        auto
                            ? '说话约 1 秒后由 tinylid 判断语种，自动下载并热加载对应模型；提前下载常用模型，切换零等待。'
                            : '新录音会使用下方标记「使用中」的模型与语言。打开右侧开关可让引擎根据语音自动选择。',
                        style: sans(
                          size: 11.3,
                          color: auto
                              ? AppColors.successInk.withValues(alpha: 0.86)
                              : AppColors.inkSoft,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                MiniSwitch(
                  value: auto,
                  onChanged: c.busy ? null : (v) => c.setAutoDetect(v),
                ),
              ],
            ),
            if (c.busy) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: AppColors.amberInk,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '录音或转写进行中：可下载并热加载模型；自动 / 手动切换请结束后操作。',
                      style: sans(
                        size: 10.5,
                        color: AppColors.amberInk,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _searchField() {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 17, color: AppColors.inkMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              style: sans(size: 12.5, color: AppColors.ink),
              cursorColor: AppColors.accent,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: '搜索语言、模型名称或代码，如 日语 / ja / English',
                hintStyle: sans(size: 12, color: AppColors.inkFaint),
              ),
            ),
          ),
          if (_search.text.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _search.clear();
                setState(() {});
              },
              child: const Padding(
                padding: EdgeInsets.all(3),
                child: Icon(
                  Icons.cancel_rounded,
                  size: 15,
                  color: AppColors.inkFaint,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChips() {
    const items = [('all', '全部'), ('loaded', '已加载'), ('offline', '已下载')];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final it in items) ...[
          _FilterChip(
            label: it.$2,
            selected: _filter == it.$1,
            onTap: () => setState(() => _filter = it.$1),
          ),
          if (it != items.last) const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _emptyResult() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.paperDeep,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.search_off_rounded,
              size: 22,
              color: AppColors.inkMuted,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '没有找到匹配的模型',
            style: sans(
              size: 13,
              weight: FontWeight.w600,
              color: AppColors.inkSoft,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '换个关键词，或切换筛选条件试试',
            style: sans(size: 11.5, color: AppColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.pine : AppColors.paper,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? AppColors.pine : AppColors.line),
        ),
        child: Text(
          label,
          style: sans(
            size: 11.2,
            weight: FontWeight.w600,
            color: selected ? AppColors.cream : AppColors.inkSoft,
          ),
        ),
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.controller, required this.model});

  final MeetingController controller;
  final ModelInfo model;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final m = model;
    final loaded = c.isModelLoaded(m.file);
    final cached = c.isModelCached(m.file);
    final bundled = m.bundled;
    final busy = c.busy;
    final auto = c.autoDetect;
    final current = !auto && loaded && c.selectedModelId == m.id;
    final dl = c.downloadOf(m.file);
    final loading = dl != null && dl.isBusy;

    String label;
    VoidCallback? onTap;
    var activeBadge = false;
    if (loading) {
      label = '';
      onTap = null;
    } else if (busy) {
      label = loaded ? '已加载' : ((cached || bundled) ? '热加载' : '下载并热加载');
      onTap = loaded ? null : () => c.loadModel(m, makeCurrent: false);
    } else if (auto) {
      label = loaded ? '已加载' : ((cached || bundled) ? '加载' : '下载并加载');
      onTap = loaded ? null : () => c.loadModel(m, makeCurrent: false);
    } else {
      label = current
          ? '使用中'
          : (loaded ? '切换使用' : ((cached || bundled) ? '加载并使用' : '下载并使用'));
      onTap = current ? null : () => c.selectManualModel(m);
      activeBadge = current;
    }

    final canManualUse = auto && loaded && !busy && !loading;
    final canClearCache = !bundled && cached && !loading;

    final badgeBg = bundled
        ? AppColors.accent
        : loaded
        ? AppColors.pine
        : cached
        ? const Color(0xFF8B6D33)
        : AppColors.paperDeep;
    final badgeFg = (bundled || loaded || cached)
        ? AppColors.cream
        : AppColors.inkSoft;

    final langsShown = m.langs.take(4).toList();
    final more = m.langs.length - langsShown.length;

    final tags = <Widget>[
      if (current)
        const _MiniTag(
          label: '使用中',
          bg: AppColors.accentSoft,
          fg: AppColors.accentDeep,
        )
      else if (bundled)
        const _MiniTag(
          label: '内置',
          bg: AppColors.amberSoft,
          fg: AppColors.amberInk,
        )
      else if (loaded)
        const _MiniTag(
          label: '已加载',
          bg: AppColors.successBg,
          fg: AppColors.successInk,
        )
      else if (cached)
        const _MiniTag(label: '已缓存', bg: AppColors.paper, fg: AppColors.inkSoft)
      else
        const _MiniTag(
          label: '未下载',
          bg: AppColors.paper,
          fg: AppColors.inkMuted,
        ),
      if (bundled && !current && loaded) ...[
        const SizedBox(width: 5),
        const _MiniTag(
          label: '已加载',
          bg: AppColors.successBg,
          fg: AppColors.successInk,
        ),
      ],
    ];

    final badge = Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: badgeBg,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        m.badge,
        style: sans(
          size: m.badge.length > 1 ? 12.5 : 15,
          weight: FontWeight.w700,
          color: badgeFg,
        ),
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Text(
                m.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: sans(
                  size: 13.5,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                  height: 1.32,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Row(mainAxisSize: MainAxisSize.min, children: tags),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '${m.nameEn} · ${formatMb(m.mb)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: sans(
            size: 10.8,
            color: AppColors.inkMuted,
            features: kTabular,
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final l in langsShown)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: AppColors.line.withValues(alpha: 0.8),
                  ),
                ),
                child: Text(
                  langDisplay(l),
                  style: sans(
                    size: 10.2,
                    color: AppColors.inkSoft,
                    height: 1.25,
                  ),
                ),
              ),
            if (more > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.paper,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '+$more',
                  style: sans(
                    size: 10.2,
                    color: AppColors.inkMuted,
                    weight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
              ),
          ],
        ),
      ],
    );

    final action = _ActionButton(
      label: label,
      onTap: onTap,
      active: activeBadge,
    );
    final links = <Widget>[
      if (canManualUse)
        _LinkText(label: '手动使用', onTap: () => c.selectManualModel(m)),
      if (canClearCache)
        _LinkText(label: '清除缓存', onTap: () => c.removeCachedModel(m)),
    ];

    return HoverBuilder(
      builder: (context, hovered) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(
          color: current
              ? const Color(0xFFFFF7F2)
              : Colors.white.withValues(alpha: hovered ? 0.9 : 0.55),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: current
                ? AppColors.accent.withValues(alpha: 0.48)
                : (hovered ? AppColors.lineStrong : AppColors.line),
          ),
          boxShadow: hovered
              ? [
                  BoxShadow(
                    color: AppColors.ink.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow = box.maxWidth < 500;
            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      badge,
                      const SizedBox(width: 12),
                      Expanded(child: info),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (loading)
                    _loadingBox(dl)
                  else
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 6,
                      children: [...links, action],
                    ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                badge,
                const SizedBox(width: 13),
                Expanded(child: info),
                const SizedBox(width: 14),
                SizedBox(
                  width: 126,
                  child: loading
                      ? _loadingBox(dl)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            action,
                            if (links.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 9,
                                runSpacing: 2,
                                children: links,
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _loadingBox(ModelDownloadState dl) {
    final String phase;
    switch (dl.phase) {
      case 'download':
        phase = dl.bundled ? '读取内置模型' : '正在下载';
        break;
      case 'cache':
        phase = '读取缓存';
        break;
      case 'decompress':
        phase = '解压模型';
        break;
      default:
        phase = '热加载中';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          phase,
          style: sans(
            size: 11,
            weight: FontWeight.w600,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 7),
        AppProgressBar(
          value: dl.phase == 'download' && dl.total > 0 ? dl.fraction : null,
          height: 5,
          color: AppColors.accent,
          background: AppColors.line,
        ),
        const SizedBox(height: 5),
        Text(
          dl.phase == 'download' && dl.total > 0
              ? '${formatMb(dl.loaded, bytes: true)} / ${formatMb(dl.total, bytes: true)}'
              : '请稍候…',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: sans(
            size: 10.2,
            color: AppColors.inkMuted,
            features: kTabular,
          ),
        ),
      ],
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: sans(size: 9.8, weight: FontWeight.w600, color: fg, height: 1.2),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onTap,
    required this.active,
  });

  final String label;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return HoverBuilder(
      enabled: enabled,
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 34,
          constraints: const BoxConstraints(minWidth: 108),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? AppColors.successBg
                : enabled
                ? (hovered ? AppColors.accent : AppColors.pine)
                : AppColors.paperDeep,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? AppColors.successLine : Colors.transparent,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(
              size: 11.8,
              weight: FontWeight.w700,
              color: active
                  ? AppColors.successInk
                  : (enabled ? AppColors.cream : AppColors.inkMuted),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinkText extends StatelessWidget {
  const _LinkText({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Text(
          label,
          style: sans(
            size: 10.5,
            weight: FontWeight.w600,
            color: hovered ? AppColors.accent : AppColors.inkMuted,
          ),
        ),
      ),
    );
  }
}
