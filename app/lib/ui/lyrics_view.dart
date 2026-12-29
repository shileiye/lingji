import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/meeting_controller.dart';
import '../models/model_catalog.dart';
import '../models/transcript.dart';
import '../theme/app_theme.dart';
import 'widgets.dart';

/// Lyrics-style transcript:
///  • playback highlights the spoken word and keeps the active line centered;
///  • tapping a word jumps the audio to that word;
///  • scrolling the lyrics and letting go jumps the audio to the centered line;
///  • during recording, scrolling up pauses auto-follow and reveals a "back to live" button.
class LyricsView extends StatefulWidget {
  const LyricsView({
    super.key,
    required this.controller,
    this.horizontalPadding = 40,
    this.compact = false,
  });

  final MeetingController controller;
  final double horizontalPadding;
  final bool compact;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final Map<int, GlobalKey> _lineKeys = <int, GlobalKey>{};

  late final AnimationController _caret;
  Timer? _settleTimer;

  bool _follow = true;
  bool _userBrowsing = false;
  bool _programmatic = false;
  int _centerGen = 0;

  int _lastActive = -1;
  int _lastCount = 0;
  bool _lastLive = false;
  bool _lastRecording = false;
  String? _lastMeetingId;

  MeetingController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScrollChanged);
    _caret = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    )..repeat(reverse: true);
    c.addListener(_onControllerChanged);
    _captureState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (c.lines.isNotEmpty) {
        _scheduleCenter(
          c.activeLineIndex < 0 ? 0 : c.activeLineIndex,
          animate: false,
          force: true,
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _captureState();
    }
  }

  @override
  void dispose() {
    c.removeListener(_onControllerChanged);
    _scroll.removeListener(_onScrollChanged);
    _settleTimer?.cancel();
    _caret.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _captureState() {
    _lastActive = c.activeLineIndex;
    _lastCount = c.lines.length;
    _lastLive = c.hasLive;
    _lastRecording = c.recording;
    _lastMeetingId = c.currentMeetingId;
  }

  void _onControllerChanged() {
    final meetingChanged = c.currentMeetingId != _lastMeetingId;
    if (meetingChanged) {
      _lastMeetingId = c.currentMeetingId;
      _follow = true;
      _userBrowsing = false;
      _settleTimer?.cancel();
      _programmatic = true;
      _centerGen++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_scroll.hasClients) _scroll.jumpTo(0);
        if (c.lines.isNotEmpty) {
          _scheduleCenter(
            c.activeLineIndex < 0 ? 0 : c.activeLineIndex,
            animate: false,
            force: true,
          );
        }
        Future.delayed(const Duration(milliseconds: 80), () {
          if (mounted) _programmatic = false;
        });
      });
    }

    if (_lastRecording && !c.recording) {
      // Recording just stopped: leave browsing mode and start from the top.
      _follow = true;
      _userBrowsing = false;
      _settleTimer?.cancel();
      _scheduleCenter(
        c.activeLineIndex < 0 ? 0 : c.activeLineIndex,
        animate: true,
        force: true,
      );
    }

    final activeChanged = c.activeLineIndex != _lastActive;
    final countChanged = c.lines.length != _lastCount;
    final liveChanged = c.hasLive != _lastLive;
    if (!meetingChanged && (activeChanged || countChanged || liveChanged)) {
      if (_follow && !_userBrowsing && c.activeLineIndex >= 0) {
        _scheduleCenter(c.activeLineIndex, animate: true);
      }
    }

    _lastActive = c.activeLineIndex;
    _lastCount = c.lines.length;
    _lastLive = c.hasLive;
    _lastRecording = c.recording;
  }

  void _scheduleCenter(int index, {bool animate = true, bool force = false}) {
    if (index < 0 || index >= c.lines.length) return;
    if (!force && (!_follow || _userBrowsing)) return;
    final gen = ++_centerGen;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _centerNow(index, animate: animate, gen: gen),
    );
  }

  void _centerNow(int index, {required bool animate, required int gen}) {
    if (!mounted || gen != _centerGen) return;
    if (index < 0 || index >= c.lines.length) return;
    final ctx = _lineKeys[index]?.currentContext;
    if (ctx != null && ctx.mounted) {
      _programmatic = true;
      final future = Scrollable.ensureVisible(
        ctx,
        alignment: 0.40,
        duration: animate ? const Duration(milliseconds: 430) : Duration.zero,
        curve: Curves.easeOutCubic,
      );
      future.whenComplete(() {
        Future.delayed(const Duration(milliseconds: 70), () {
          if (mounted && gen == _centerGen) _programmatic = false;
        });
      });
    } else if (_scroll.hasClients) {
      final pos = _scroll.position;
      final est = index * 92.0 - pos.viewportDimension * 0.36;
      _programmatic = true;
      _scroll.jumpTo(est.clamp(0.0, pos.maxScrollExtent).toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && gen == _centerGen) {
          _centerNow(index, animate: false, gen: gen);
        }
      });
      Future.delayed(const Duration(milliseconds: 140), () {
        if (mounted && gen == _centerGen) _programmatic = false;
      });
    }
  }

  void _onScrollChanged() {
    if (_programmatic) return;
    if (c.lines.isEmpty || c.mode == MeetingMode.empty) return;
    if (!_userBrowsing) {
      _userBrowsing = true;
      _follow = false;
      if (mounted) setState(() {});
    }
    _settleTimer?.cancel();
    _settleTimer = Timer(
      const Duration(milliseconds: 330),
      _settleManualScroll,
    );
  }

  void _settleManualScroll() {
    if (!mounted) return;
    if (c.recording || !c.audioAvailable) {
      // Keep the follow button visible; recording cannot seek backwards yet.
      return;
    }
    final line = _lineAtViewportCenter();
    if (line == null) return;
    if (mounted) {
      setState(() {
        _userBrowsing = false;
        _follow = true;
      });
    } else {
      _userBrowsing = false;
      _follow = true;
    }
    unawaited(c.seekTo(line.start + 0.02, play: c.isPlaying));
  }

  LyricLine? _lineAtViewportCenter() {
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached) return null;
    final centerGlobal = viewportBox.localToGlobal(
      Offset(viewportBox.size.width / 2, viewportBox.size.height / 2),
    );
    LyricLine? best;
    var bestDist = double.infinity;
    for (final line in c.lines) {
      if (line.isTransient) continue;
      final ctx = _lineKeys[line.index]?.currentContext;
      final box = ctx?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero);
      final centerY = top.dy + box.size.height / 2;
      final dist = (centerY - centerGlobal.dy).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = line;
      }
    }
    return best;
  }

  void _resumeFollow() {
    _settleTimer?.cancel();
    setState(() {
      _follow = true;
      _userBrowsing = false;
    });
    _scheduleCenter(c.activeLineIndex, animate: true, force: true);
  }

  void _onWordTap(TranscriptWord w) {
    if (c.recording || !c.audioAvailable) return;
    _follow = true;
    _userBrowsing = false;
    unawaited(c.seekTo(w.start, play: true));
  }

  void _onLineTap(LyricLine line) {
    if (c.recording || !c.audioAvailable) return;
    _follow = true;
    _userBrowsing = false;
    unawaited(c.seekTo(line.start + 0.02, play: true));
  }

  @override
  Widget build(BuildContext context) {
    if (c.lines.isEmpty) return const SizedBox.shrink();
    final pad = widget.compact ? 16.0 : widget.horizontalPadding;
    return Stack(
      children: [
        Positioned.fill(
          child: Container(
            key: _viewportKey,
            child: Scrollbar(
              controller: _scroll,
              interactive: true,
              thickness: 5,
              radius: const Radius.circular(3),
              child: ListView.builder(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(pad, 112, pad + 8, 168),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                itemCount: c.lines.length,
                itemBuilder: (context, i) {
                  final line = c.lines[i];
                  final prev = i > 0 ? c.lines[i - 1] : null;
                  final gap = prev == null
                      ? 0.0
                      : (line.paragraph != prev.paragraph ? 26.0 : 10.0);
                  final key = _lineKeys.putIfAbsent(
                    line.index,
                    () => GlobalKey(),
                  );
                  final isActive = i == c.activeLineIndex;
                  final clickable = c.audioAvailable && !c.recording;
                  return _LyricLineTile(
                    key: key,
                    line: line,
                    topGap: gap,
                    isActive: isActive,
                    isPast: i < c.activeLineIndex,
                    activeWordId: c.activeWordId,
                    clickable: clickable,
                    compact: widget.compact,
                    caret: _caret,
                    onWordTap: _onWordTap,
                    onLineTap: _onLineTap,
                  );
                },
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 58,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.paper,
                    AppColors.paper.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 72,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    AppColors.paper,
                    AppColors.paper.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_userBrowsing && c.lines.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: 16,
            child: Center(
              child: _FollowButton(
                label: c.recording ? '回到实时' : '回到当前句',
                icon: c.recording
                    ? Icons.arrow_downward_rounded
                    : Icons.my_location_rounded,
                onTap: _resumeFollow,
              ),
            ),
          ),
      ],
    );
  }
}

class _FollowButton extends StatelessWidget {
  const _FollowButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.pine,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: AppColors.pine.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.amber),
            const SizedBox(width: 7),
            Text(
              label,
              style: sans(
                size: 12.5,
                weight: FontWeight.w600,
                color: AppColors.cream,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricLineTile extends StatelessWidget {
  const _LyricLineTile({
    super.key,
    required this.line,
    required this.topGap,
    required this.isActive,
    required this.isPast,
    required this.activeWordId,
    required this.clickable,
    required this.compact,
    required this.caret,
    required this.onWordTap,
    required this.onLineTap,
  });

  final LyricLine line;
  final double topGap;
  final bool isActive;
  final bool isPast;
  final int? activeWordId;
  final bool clickable;
  final bool compact;
  final Animation<double> caret;
  final ValueChanged<TranscriptWord> onWordTap;
  final ValueChanged<LyricLine> onLineTap;

  @override
  Widget build(BuildContext context) {
    final fs = compact ? 22.5 : 27.0;
    final baseWeight = isActive
        ? (line.isLive ? FontWeight.w500 : FontWeight.w600)
        : FontWeight.w500;
    final baseColor = isActive
        ? (line.isLive ? AppColors.ink.withValues(alpha: 0.88) : AppColors.ink)
        : line.isPending
        ? AppColors.ink.withValues(alpha: 0.62)
        : AppColors.ink.withValues(alpha: isPast ? 0.36 : 0.56);

    Widget? gutter;
    if (line.isPending) {
      gutter = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.55),
            shape: BoxShape.circle,
          ),
        ),
      );
    } else if (line.isLive) {
      gutter = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: caret,
            builder: (context, _) => Opacity(
              opacity: 0.3 + 0.7 * caret.value,
              child: Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            '实时',
            style: sans(
              size: 10.5,
              weight: FontWeight.w700,
              color: AppColors.accent,
              letterSpacing: 1,
            ),
          ),
        ],
      );
    } else {
      final tsStyle = sans(
        size: compact ? 10.5 : 11.5,
        weight: isActive ? FontWeight.w700 : FontWeight.w500,
        color: isActive
            ? AppColors.accent
            : (isPast ? AppColors.inkFaint : AppColors.inkMuted),
        features: kTabular,
        letterSpacing: 0.2,
      );
      final label = Text(formatDuration(line.start), style: tsStyle);
      gutter = clickable
          ? Tooltip(
              message: '从这句开始播放',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onLineTap(line),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: label,
                ),
              ),
            )
          : label;
    }

    final words = <Widget>[];
    for (var i = 0; i < line.words.length; i++) {
      final w = line.words[i];
      final leading = i > 0 && !w.join ? ' ' : '';
      final isWordActive = isActive && activeWordId == w.id;
      final isLiveLast = line.isLive && i == line.words.length - 1;
      words.add(
        _WordChip(
          word: w,
          leading: leading,
          fontSize: fs,
          baseWeight: baseWeight,
          baseColor: baseColor,
          active: isWordActive,
          liveActive: isLiveLast,
          clickable: clickable,
          caret: isLiveLast ? caret : null,
          onTap: clickable ? () => onWordTap(w) : null,
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: compact ? 48 : 64,
            child: Padding(
              padding: EdgeInsets.only(top: compact ? 8 : 11, right: 8),
              child: Align(alignment: Alignment.topLeft, child: gutter),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 0,
              runSpacing: 0,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: words,
            ),
          ),
        ],
      ),
    );
  }
}

class _WordChip extends StatelessWidget {
  const _WordChip({
    required this.word,
    required this.leading,
    required this.fontSize,
    required this.baseWeight,
    required this.baseColor,
    required this.active,
    required this.liveActive,
    required this.clickable,
    required this.caret,
    required this.onTap,
  });

  final TranscriptWord word;
  final String leading;
  final double fontSize;
  final FontWeight baseWeight;
  final Color baseColor;
  final bool active;
  final bool liveActive;
  final bool clickable;
  final Animation<double>? caret;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget buildChip(bool hovered) {
      final highlighted = active || liveActive;
      final bg = liveActive
          ? AppColors.accent
          : active
          ? AppColors.amber
          : hovered
          ? AppColors.ink.withValues(alpha: 0.055)
          : Colors.transparent;
      final fg = liveActive
          ? AppColors.cream
          : (active ? AppColors.ink : baseColor);
      final style = serif(
        size: fontSize,
        weight: highlighted ? FontWeight.w700 : baseWeight,
        color: fg,
        height: 1.55,
      );
      final leadStyle = serif(
        size: fontSize,
        weight: baseWeight,
        color: baseColor,
        height: 1.55,
      );
      final row = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading.isNotEmpty) Text(leading, style: leadStyle),
          Flexible(
            child: Container(
              padding: highlighted
                  ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5)
                  : const EdgeInsets.symmetric(horizontal: 1, vertical: 1.5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                word.displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ),
          if (caret != null)
            FadeTransition(
              opacity: caret!,
              child: Container(
                width: 2.6,
                height: fontSize * 0.92,
                margin: const EdgeInsets.only(left: 3),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
        ],
      );
      if (!clickable) return row;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: row,
      );
    }

    if (!clickable) return buildChip(false);
    return HoverBuilder(builder: (context, hovered) => buildChip(hovered));
  }
}
