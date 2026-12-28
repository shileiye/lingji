import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

class InspectorPanel extends StatelessWidget {
  const InspectorPanel({
    super.key,
    required this.controller,
    required this.onOpenLibrary,
  });

  final MeetingController controller;
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(4, 26, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '现场面板',
                style: serif(
                  size: 18,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              const AppPill(
                label: '本地推理',
                icon: Icons.lock_outline_rounded,
                bg: AppColors.successBg,
                border: AppColors.successLine,
                fg: AppColors.successInk,
                fontSize: 10.5,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _LidCard(controller: controller),
          const SizedBox(height: 14),
          _ModelCard(controller: controller, onOpenLibrary: onOpenLibrary),
          const SizedBox(height: 14),
          _StatsCard(controller: controller),
          const SizedBox(height: 14),
          const _TipsCard(),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'tinyasr v10 · WebAssembly · 本地推理',
              style: sans(
                size: 10.5,
                color: AppColors.inkFaint,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
        boxShadow: [
          BoxShadow(
            color: AppColors.ink.withValues(alpha: 0.035),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.icon,
    required this.title,
    this.trailing,
    this.iconColor = AppColors.accent,
    this.iconBg = AppColors.accentSoft,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;
  final Color iconColor;
  final Color iconBg;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 15, color: iconColor),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            style: sans(
              size: 13.5,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _LidCard extends StatelessWidget {
  const _LidCard({required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final top = c.lidTop;
    final hasResult = top.isNotEmpty;
    final confidence = c.lidConfidence ?? (hasResult ? top.first.p : 0);
    final String emptyText;
    if (c.recording) {
      emptyText = c.autoDetect
          ? '正在聆听，说话约 1 秒后自动判断语言，并热切换对应模型。'
          : '正在聆听 · 手动模式（${langDisplay(c.activeLang)}），不会自动切换语言。';
    } else if (c.transcribing) {
      emptyText = c.autoDetect
          ? '正在分析音频中的语言…'
          : '正在使用 ${langDisplay(c.activeLang)} 转写音频…';
    } else if (c.mode == MeetingMode.ready) {
      emptyText = '回放已保存的会议 · ${langDisplay(c.activeLang)}';
    } else {
      emptyText = c.autoDetect
          ? '开始说话后自动判断语种。支持中文、英语、日语、韩语等 75 种语言。'
          : '手动模式：新录音使用 ${langDisplay(c.selectedLang)}。在「模型库」中开启自动识别后，即可根据语音自动切换语种。';
    }
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            icon: Icons.travel_explore_rounded,
            title: '实时语言',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.paper,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                'tinylid',
                style: sans(
                  size: 10,
                  weight: FontWeight.w600,
                  color: AppColors.inkMuted,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (!hasResult)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.amberSoft.withValues(alpha: 0.7),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 17,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    emptyText,
                    style: sans(
                      size: 12,
                      color: AppColors.inkSoft,
                      height: 1.6,
                    ),
                  ),
                ),
              ],
            )
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    langDisplay(top.first.lang),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: serif(
                      size: 25,
                      weight: FontWeight.w700,
                      color: AppColors.ink,
                      height: 1.15,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${(confidence * 100).round()}%',
                  style: sans(
                    size: 17,
                    weight: FontWeight.w700,
                    color: AppColors.accent,
                    features: kTabular,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              c.lidSure ? '语言判断可信' : '把握不足，继续聆听以确认',
              style: sans(
                size: 11,
                weight: FontWeight.w500,
                color: c.lidSure ? AppColors.successInk : AppColors.amberInk,
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < top.length && i < 4; i++) ...[
              _LidBar(candidate: top[i], primary: i == 0),
              if (i < top.length - 1 && i < 3) const SizedBox(height: 8),
            ],
            if (c.lidSpeechSec != null) ...[
              const SizedBox(height: 12),
              Text(
                '基于 ${(c.lidSpeechSec ?? 0).toStringAsFixed(1)} 秒语音 · 判定阈值 ${((c.lidMinP ?? 0) * 100).round()}%',
                style: sans(
                  size: 10.3,
                  color: AppColors.inkMuted,
                  features: kTabular,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _LidBar extends StatelessWidget {
  const _LidBar({required this.candidate, required this.primary});

  final LidCandidate candidate;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final p = candidate.p.clamp(0.0, 1.0);
    return Row(
      children: [
        SizedBox(
          width: 82,
          child: Text(
            langDisplay(candidate.lang),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: sans(
              size: 11.2,
              weight: primary ? FontWeight.w600 : FontWeight.w500,
              color: primary ? AppColors.ink : AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              height: 5,
              color: AppColors.line.withValues(alpha: 0.75),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: p <= 0 ? 0 : p.clamp(0.02, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: primary ? AppColors.accent : AppColors.amber,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 32,
          child: Text(
            '${(p * 100).round()}%',
            textAlign: TextAlign.right,
            style: sans(
              size: 10.8,
              weight: primary ? FontWeight.w700 : FontWeight.w500,
              color: primary ? AppColors.ink : AppColors.inkMuted,
              features: kTabular,
            ),
          ),
        ),
      ],
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.controller, required this.onOpenLibrary});

  final MeetingController controller;
  final VoidCallback onOpenLibrary;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pending = c.pendingModel;
    final model = pending ?? c.activeModel ?? c.selectedModel;
    final langCode = c.displayLangCode;
    final loaded = c.loadedModels.contains(model.file);
    final langs = model.langs;
    final shown = langs.take(5).toList();
    final rest = langs.skip(5).toList();

    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            icon: Icons.memory_rounded,
            title: '当前模型',
            iconColor: AppColors.successInk,
            iconBg: AppColors.successBg,
            trailing: AppPill(
              label: c.autoDetect ? '自动识别' : '手动选择',
              bg: c.autoDetect
                  ? AppColors.amberSoft.withValues(alpha: 0.7)
                  : AppColors.paper,
              border: c.autoDetect
                  ? AppColors.amber.withValues(alpha: 0.55)
                  : AppColors.line,
              fg: c.autoDetect ? AppColors.amberInk : AppColors.inkSoft,
              fontSize: 10.5,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: model.bundled ? AppColors.accent : AppColors.pine,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  model.badge,
                  style: sans(
                    size: model.badge.length > 1 ? 12 : 15,
                    weight: FontWeight.w700,
                    color: AppColors.cream,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: sans(
                        size: 13.2,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${model.file} · ${formatMb(model.mb)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sans(
                        size: 10.5,
                        color: AppColors.inkMuted,
                        features: kTabular,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (pending != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '正在热切换到「${pending.name}」…',
                    style: sans(
                      size: 11.2,
                      color: AppColors.inkSoft,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final l in shown)
                _LangChip(
                  label: langDisplay(l),
                  selected: l == langCode,
                  onTap: (!c.autoDetect && !c.busy)
                      ? () => c.selectManualLanguage(l)
                      : null,
                ),
              if (rest.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: '更多语言',
                  padding: EdgeInsets.zero,
                  color: AppColors.surface,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  onSelected: c.autoDetect || c.busy
                      ? null
                      : (l) => c.selectManualLanguage(l),
                  itemBuilder: (context) => [
                    for (final l in rest)
                      PopupMenuItem<String>(
                        value: l,
                        height: 38,
                        child: Row(
                          children: [
                            Icon(
                              l == langCode
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 15,
                              color: l == langCode
                                  ? AppColors.accent
                                  : AppColors.inkFaint,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              langDisplay(l),
                              style: sans(size: 12.5, color: AppColors.ink),
                            ),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.paper,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '更多 +${rest.length}',
                          style: sans(
                            size: 10.8,
                            color: AppColors.inkSoft,
                            weight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.expand_more_rounded,
                          size: 13,
                          color: AppColors.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: loaded ? AppColors.mint : AppColors.inkFaint,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  loaded ? '已热加载到识别引擎' : '尚未加载到内存',
                  style: sans(size: 10.8, color: AppColors.inkSoft),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpenLibrary,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 3,
                    horizontal: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '模型库',
                        style: sans(
                          size: 11.5,
                          weight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 13,
                        color: AppColors.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LangChip extends StatelessWidget {
  const _LangChip({required this.label, required this.selected, this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: selected ? AppColors.amberSoft : AppColors.paper,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected
              ? AppColors.amber.withValues(alpha: 0.7)
              : AppColors.line,
        ),
      ),
      child: Text(
        label,
        style: sans(
          size: 10.8,
          weight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppColors.ink : AppColors.inkSoft,
        ),
      ),
    );
    if (onTap == null) return chip;
    return Semantics(
      button: true,
      selected: selected,
      label: '选择语言 $label',
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: chip,
        ),
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.controller});

  final MeetingController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final chars = c.charCount;
    final hasMeeting = c.mode != MeetingMode.empty;
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardHeader(
            icon: Icons.notes_rounded,
            title: '本次会议',
            iconColor: AppColors.inkSoft,
            iconBg: AppColors.paperDeep,
          ),
          const SizedBox(height: 12),
          _StatRow(
            label: '日期',
            value: hasMeeting ? shortDateLabel(c.createdAt) : '—',
          ),
          _StatRow(
            label: '时长',
            value: c.duration > 0.05 ? formatDuration(c.duration) : '—',
          ),
          _StatRow(label: '字数', value: hasMeeting ? '$chars 字' : '—'),
          _StatRow(label: '识别模式', value: c.autoDetect ? '自动识别语言' : '手动选择模型'),
          _StatRow(
            label: '音频',
            value: c.recording ? '正在录制' : (c.audioAvailable ? '已就绪' : '暂无音频'),
            last: true,
          ),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value, this.last = false});

  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 7),
      child: Row(
        children: [
          Text(label, style: sans(size: 11.5, color: AppColors.inkMuted)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: sans(
                size: 11.8,
                weight: FontWeight.w600,
                color: AppColors.ink,
                features: kTabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TipsCard extends StatelessWidget {
  const _TipsCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppColors.amberSoft.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.36)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lightbulb_outline_rounded,
                size: 15,
                color: AppColors.amberInk,
              ),
              const SizedBox(width: 7),
              Text(
                '小提示',
                style: sans(
                  size: 12.5,
                  weight: FontWeight.w700,
                  color: AppColors.amberInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          _Tip(index: '1', text: '播放时点击任意文字，录音会直接跳到那个词。'),
          const SizedBox(height: 6),
          _Tip(index: '2', text: '上下滚动歌词并停住，录音会自动定位到居中的那句。'),
          const SizedBox(height: 6),
          _Tip(index: '3', text: '录音中向上滚动可回看前文，点「回到实时」继续跟随。'),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.index, required this.text});

  final String index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 16,
          height: 16,
          margin: const EdgeInsets.only(top: 1.5),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.amber.withValues(alpha: 0.55),
            shape: BoxShape.circle,
          ),
          child: Text(
            index,
            style: sans(
              size: 9.5,
              weight: FontWeight.w700,
              color: AppColors.amberInk,
              height: 1,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: sans(size: 11.3, color: AppColors.amberInk, height: 1.55),
          ),
        ),
      ],
    );
  }
}
