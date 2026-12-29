import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/meeting.dart';
import '../models/model_catalog.dart';
import '../models/transcript.dart';
import '../services/engine_bridge.dart';
import '../services/export_service.dart';
import '../services/id3_lyrics.dart';
import '../services/native_engine_bridge.dart';

enum ViewMode { lyrics, transcript }

enum EnginePhase { booting, ready, error }

enum MeetingMode { empty, recording, transcribing, ready }

enum NoticeKind { info, success, warning, error, loading }

class ModelDownloadState {
  const ModelDownloadState({
    required this.file,
    required this.phase,
    this.loaded = 0,
    this.total = 0,
    this.bundled = false,
    this.cached = false,
    this.message,
  });

  final String file;

  /// download / cache / decompress / load / error
  final String phase;
  final double loaded;
  final double total;
  final bool bundled;
  final bool cached;
  final String? message;

  double get fraction => total > 0 ? (loaded / total).clamp(0.0, 1.0) : 0.0;
  bool get isDownloading => phase == 'download';
  bool get isBusy =>
      phase == 'download' ||
      phase == 'cache' ||
      phase == 'decompress' ||
      phase == 'load';
}

/// Choice when an imported audio file already carries embedded lyrics.
enum ImportChoice { lyrics, asr }

class ImportLyricsInfo {
  const ImportLyricsInfo({
    required this.fileName,
    required this.lineCount,
    required this.duration,
    this.title,
  });

  final String fileName;
  final String? title;
  final int lineCount;
  final double duration;
}

typedef ImportLyricsPrompt = Future<ImportChoice?> Function(ImportLyricsInfo info);

const List<double> kPlaybackRates = [1.0, 1.25, 1.5, 2.0];

class MeetingController extends ChangeNotifier {
  MeetingController({EngineBridge? engine})
    : _engine = engine ?? createEngineBridge();

  final EngineBridge _engine;

  // ---- engine / models ----
  EnginePhase phase = EnginePhase.booting;
  double initProgress = 0;
  String initText = '正在启动离线语音引擎…';
  String? bootError;
  Set<String> loadedModels = <String>{};
  Set<String> cachedModels = <String>{};
  final Map<String, ModelDownloadState> downloads =
      <String, ModelDownloadState>{};
  bool autoDetect = true;
  ViewMode viewMode = ViewMode.lyrics;
  final ValueNotifier<ViewMode> viewModeNotifier = ValueNotifier<ViewMode>(
    ViewMode.lyrics,
  );
  String selectedModelId = 'zh';
  String selectedLang = 'zh-Hans';
  final Map<String, String> variantPrefs = <String, String>{};
  String activeModelFile = 'zh.tzf';
  String activeLang = 'zh-Hans';
  String? pendingModelFile;
  String? pendingLang;

  // ---- meeting state ----
  MeetingMode mode = MeetingMode.empty;
  bool recording = false;
  bool recordingPaused = false;
  bool transcribing = false;
  bool processing = false;
  bool audioAvailable = false;
  bool isPlaying = false;
  double position = 0;
  double duration = 0;
  double rate = 1.0;
  double liveLevel = 0;
  double? fileProgress;

  String title = '';
  int? createdAt;
  String? currentMeetingId;
  String? currentSource; // recording / file / history

  List<TranscriptWord> words = <TranscriptWord>[];
  List<TranscriptWord> partialOpen = <TranscriptWord>[];
  List<TranscriptWord> partialTail = <TranscriptWord>[];
  List<LyricLine> lines = <LyricLine>[];
  int activeLineIndex = -1;
  int? activeWordId;

  List<MeetingRecord> history = <MeetingRecord>[];

  /// Set by the UI to ask the user whether to import embedded lyrics or
  /// re-recognize the speech. When null (headless/tests) lyrics are imported.
  ImportLyricsPrompt? importLyricsPrompt;

  // ---- status / language ID ----
  String? notice;
  NoticeKind noticeKind = NoticeKind.info;
  double? noticeProgress;
  List<LidCandidate> lidTop = <LidCandidate>[];
  double? lidConfidence;
  double? lidSpeechSec;
  double? lidMinP;
  bool lidSure = false;

  int _nextWordId = 1;
  String _lastLangBase = 'zh';
  Timer? _audioTicker;
  Timer? _titleDebounce;
  Timer? _persistTimer;
  DateTime? _lastPersistAt;
  DateTime? _lastCommitSaveAt;
  Future<void> _saveChain = Future.value();
  bool _historySaveErrorShown = false;
  bool _disposed = false;

  // ---- getters ----
  bool get isReady => phase == EnginePhase.ready;
  bool get busy => recording || processing || transcribing;
  bool get hasLive => partialOpen.isNotEmpty || partialTail.isNotEmpty;
  bool get hasTranscript => words.isNotEmpty || hasLive;
  bool get hasContent =>
      mode != MeetingMode.empty && (hasTranscript || audioAvailable);
  bool get isManual => !autoDetect;
  bool get canContinueRecording =>
      isReady && !busy && mode == MeetingMode.ready && currentMeetingId != null;

  ModelInfo get selectedModel =>
      kModelsById[selectedModelId] ?? kModelCatalog.first;
  ModelInfo? get activeModel => modelByFile(activeModelFile);
  ModelInfo? get pendingModel =>
      pendingModelFile == null ? null : modelByFile(pendingModelFile!);

  String get displayLangCode => pendingLang ?? activeLang;
  String get displayModelFile => pendingModelFile ?? activeModelFile;
  String get displayLangLabel => langDisplay(displayLangCode);
  ModelInfo? get displayModel => modelByFile(displayModelFile);

  double get progress =>
      duration > 0 ? (position / duration).clamp(0.0, 1.0) : 0.0;
  String get plainText => buildPlainTranscript(words);

  int get charCount {
    var n = 0;
    for (final w in words) {
      if (!w.isBreak) n += w.displayText.runes.length;
    }
    for (final w in partialOpen) {
      n += w.displayText.runes.length;
    }
    for (final w in partialTail) {
      n += w.displayText.runes.length;
    }
    return n;
  }

  String get titleOrDefault => title.trim().isEmpty ? '未命名会议' : title.trim();

  String get statusLine {
    if (recordingPaused) return '录音已暂停 · 点击继续';
    if (recording) return '正在录音 · 实时转写';
    if (processing) return '正在整理全文';
    if (transcribing) return '正在转写音频';
    if (mode == MeetingMode.ready) return '点击文字或滚动歌词，定位到对应语音';
    return '把会议，听成文字';
  }

  bool isModelLoaded(String file) => loadedModels.contains(file);
  bool isModelCached(String file) => cachedModels.contains(file);
  ModelDownloadState? downloadOf(String file) => downloads[file];

  // ---- lifecycle ----
  Future<void> init() async {
    phase = EnginePhase.booting;
    bootError = null;
    initProgress = 0;
    initText = '正在启动离线语音引擎…';
    _safeNotify();
    _engine.setEventHandler(_onEngineEvent);
    _startAudioTicker();
    try {
      final base = Uri.base;
      String abs(String rel) => base.resolve(rel).toString();
      final options = <String, dynamic>{
        'catalog': kModelCatalog
            .map((m) => m.toCatalogJson())
            .toList(growable: false),
        'remoteBases': const [
          'https://gh-proxy.com/https://raw.githubusercontent.com/dkaraush/tinyasr/main/',
          'https://raw.githubusercontent.com/dkaraush/tinyasr/main/',
          'https://hf-mirror.com/TelegramMessenger/TinyASR/resolve/main/',
        ],
        'bundled': {'zh.tzf': abs('models/cache/zh.tzf.gz')},
        'runtimeBase': abs('models/runtime/'),
        'defaultLang': 'zh',
      };
      final res = await _engine.init(options);
      loadedModels = _stringSet(res['loaded']);
      cachedModels = _stringSet(res['cached']);
      phase = EnginePhase.ready;
      initProgress = 1;
      initText = '准备就绪';
      title = _defaultTitle();
      try {
        final raw = await _engine.listHistory();
        history = raw.map(MeetingRecord.fromJson).toList();
      } catch (_) {
        history = <MeetingRecord>[];
      }
      _safeNotify();
    } catch (e) {
      phase = EnginePhase.error;
      bootError = _friendlyError(e);
      _safeNotify();
    }
  }

  Future<void> retryBoot() => init();

  void _startAudioTicker() {
    _audioTicker?.cancel();
    _audioTicker = Timer.periodic(
      const Duration(milliseconds: 90),
      (_) => _onAudioTick(),
    );
  }

  void _onAudioTick() {
    if (_disposed || phase != EnginePhase.ready || recording) return;
    if (!audioAvailable) return;
    final st = _engine.audioState();
    _applyAudioState(st, notify: true);
  }

  @override
  void dispose() {
    _disposed = true;
    _audioTicker?.cancel();
    _titleDebounce?.cancel();
    _persistTimer?.cancel();
    viewModeNotifier.dispose();
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // ---- notices ----
  void _setNotice(
    String text, {
    NoticeKind kind = NoticeKind.info,
    double? progress,
  }) {
    notice = text;
    noticeKind = kind;
    noticeProgress = progress;
    _safeNotify();
  }

  void dismissNotice() {
    notice = null;
    noticeProgress = null;
    _safeNotify();
  }

  void announce(String text, {NoticeKind kind = NoticeKind.info}) {
    _setNotice(text, kind: kind);
  }

  // ---- engine events ----
  void _onEngineEvent(Map<String, dynamic> ev) {
    if (_disposed) return;
    final type = ev['type']?.toString() ?? '';
    switch (type) {
      case 'initProgress':
        initProgress = _asDouble(ev['value'], initProgress);
        initText = (ev['text'] ?? initText).toString();
        _safeNotify();
        break;
      case 'modelEvent':
        _onModelEvent(ev);
        break;
      case 'recTick':
        if (recording) {
          if (!recordingPaused) {
            final elapsed = _asDouble(ev['elapsed'], duration);
            if (elapsed.isFinite && elapsed >= 0) {
              duration = elapsed;
              position = duration;
            }
            liveLevel = _asDouble(ev['level'], 0).clamp(0.0, 1.0);
            _scheduleIncrementalSave();
          } else {
            liveLevel = 0;
          }
          _refreshStreamingActive();
          _safeNotify();
        }
        break;
      case 'recordState':
        if (recording && ev['paused'] is bool) {
          recordingPaused = ev['paused'] == true;
          if (recordingPaused) liveLevel = 0;
          _safeNotify();
        }
        break;
      case 'lid':
        _onLidEvent(ev);
        break;
      case 'status':
        _onStatusEvent(ev);
        break;
      case 'events':
        final raw = ev['ev'];
        _applyEvents(
          raw is List ? raw : const [],
          reset: ev['reset'] == true,
          isFinal: ev['final'] == true,
        );
        _safeNotify();
        break;
      case 'audioReady':
        _onAudioReady(ev);
        break;
      case 'sessionState':
        if (ev['state'] == 'stopped') _onStopped();
        break;
      case 'fileDecode':
        _beginFile(ev['name']?.toString() ?? '导入的音频');
        break;
      case 'fileProgress':
        fileProgress = _asDouble(ev['done'], 0).clamp(0.0, 1.0);
        if (transcribing) {
          notice = '正在转写… ${(fileProgress! * 100).round()}%';
          noticeKind = NoticeKind.loading;
          noticeProgress = fileProgress;
        }
        _safeNotify();
        break;
      case 'fileDone':
        _onFileDone(_asDouble(ev['rtf'], 0));
        break;
      case 'error':
        final msg = (ev['message'] ?? '未知错误').toString();
        processing = false;
        _setNotice('引擎错误：${_friendlyError(msg)}', kind: NoticeKind.error);
        break;
      default:
        break;
    }
  }

  void _onModelEvent(Map<String, dynamic> ev) {
    final file = (ev['file'] ?? '').toString();
    final model = modelByFile(file);
    final name = model?.name ?? file;
    final eventPhase = (ev['phase'] ?? '').toString();
    final bundled = ev['bundled'] == true || (model?.bundled ?? false);
    switch (eventPhase) {
      case 'download':
        final loaded = _asDouble(ev['loaded'], 0);
        final total = _asDouble(ev['total'], (model?.mb ?? 35) * 1e6);
        downloads[file] = ModelDownloadState(
          file: file,
          phase: 'download',
          loaded: loaded,
          total: total,
          bundled: bundled,
        );
        if (phase == EnginePhase.booting) {
          initProgress =
              0.3 + 0.62 * (total > 0 ? (loaded / total).clamp(0.0, 1.0) : 0);
          initText = '正在加载内置中文模型…';
        } else if (phase == EnginePhase.ready) {
          notice = bundled ? '正在读取内置中文模型…' : '正在下载「$name」模型…';
          noticeKind = NoticeKind.loading;
          noticeProgress = total > 0 ? (loaded / total).clamp(0.0, 1.0) : null;
        }
        _safeNotify();
        break;
      case 'cache':
        downloads[file] = ModelDownloadState(
          file: file,
          phase: 'cache',
          cached: true,
        );
        if (phase == EnginePhase.ready) {
          notice = '正在从本地缓存加载「$name」…';
          noticeKind = NoticeKind.loading;
          noticeProgress = null;
        }
        _safeNotify();
        break;
      case 'decompress':
        downloads[file] = ModelDownloadState(
          file: file,
          phase: 'decompress',
          cached: ev['source'] == 'cache',
        );
        if (phase == EnginePhase.booting) {
          initProgress = 0.95;
          initText = '解压内置中文模型…';
        } else if (phase == EnginePhase.ready) {
          notice = '正在解压「$name」模型…';
          noticeKind = NoticeKind.loading;
          noticeProgress = null;
        }
        _safeNotify();
        break;
      case 'load':
        downloads[file] = ModelDownloadState(
          file: file,
          phase: 'load',
          cached: ev['cached'] == true,
        );
        if (phase == EnginePhase.booting) {
          initProgress = 0.98;
          initText = '载入中文模型到引擎…';
        } else if (phase == EnginePhase.ready) {
          notice = '正在热加载「$name」到识别引擎…';
          noticeKind = NoticeKind.loading;
          noticeProgress = null;
        }
        _safeNotify();
        break;
      case 'loaded':
        downloads.remove(file);
        loadedModels = {...loadedModels, file};
        if (ev['cached'] == true && !bundled) {
          cachedModels = {...cachedModels, file};
        }
        if (phase == EnginePhase.booting) {
          initProgress = 1;
          initText = '准备就绪';
        } else if (phase == EnginePhase.ready) {
          final ms = _asDouble(ev['ms'], 0);
          if (noticeKind != NoticeKind.loading ||
              (notice ?? '').contains('热加载')) {
            notice =
                '「$name」已加载${ms > 0 ? '（${(ms / 1000).toStringAsFixed(1)} 秒）' : ''}，可立即使用';
            noticeKind = NoticeKind.success;
            noticeProgress = null;
          }
        }
        _safeNotify();
        break;
      case 'error':
        downloads.remove(file);
        _setNotice(
          '模型「$name」加载失败：${_friendlyError(ev['message'])}',
          kind: NoticeKind.error,
        );
        break;
      default:
        break;
    }
  }

  void _onLidEvent(Map<String, dynamic> ev) {
    final rawTop = ev['top'];
    if (rawTop is List) {
      lidTop = rawTop
          .whereType<Map>()
          .map((m) => LidCandidate.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false);
    }
    lidConfidence = lidTop.isEmpty ? null : lidTop.first.p;
    lidSpeechSec = _asDouble(ev['speechSec'], 0);
    lidMinP = _asDouble(ev['minP'], 0);
    lidSure = ev['sure'] == true;
    if (lidSure && lidTop.isNotEmpty) {
      final b = baseLang(lidTop.first.lang);
      if (kModelForLanguage.containsKey(b)) _lastLangBase = b;
    }
    _safeNotify();
  }

  void _onStatusEvent(Map<String, dynamic> ev) {
    final code = (ev['code'] ?? '').toString();
    final langRaw = (ev['lang'] ?? '').toString();
    final p = _asDouble(ev['p'], 0);
    final pct = (p * 100).round();
    final file = (ev['file'] ?? '').toString();
    final model = file.isEmpty ? null : modelByFile(file);
    switch (code) {
      case 'switching':
        pendingModelFile = file;
        pendingLang = resolveModelLang(model, langRaw, prefs: variantPrefs);
        final need = ev['needDownload'] == true;
        _setNotice(
          '检测到 ${langDisplay(langRaw)}（$pct%），正在切换到「${model?.name ?? file}」${need ? '，首次使用需下载模型' : ''}…',
          kind: NoticeKind.loading,
        );
        break;
      case 'switched':
        pendingModelFile = null;
        pendingLang = null;
        if (file.isNotEmpty) activeModelFile = file;
        activeLang = resolveModelLang(
          model ?? modelByFile(activeModelFile),
          langRaw,
          prefs: variantPrefs,
        );
        _lastLangBase = baseLang(langRaw);
        final live = ev['live'] == true;
        final sure = ev['sure'] == true;
        _setNotice(
          live
              ? '已切换到 ${langDisplay(activeLang)}（${sure ? '自动识别' : '最接近的语言'}，$pct%），已重放当前录音'
              : '已切换到 ${langDisplay(activeLang)}（${sure ? '自动识别' : '最接近的语言'}，$pct%），正在重放录音整理全文',
          kind: NoticeKind.success,
        );
        break;
      case 'confirmed':
        pendingModelFile = null;
        pendingLang = null;
        if (file.isNotEmpty) activeModelFile = file;
        activeLang = resolveModelLang(
          model ?? modelByFile(activeModelFile),
          langRaw,
          prefs: variantPrefs,
        );
        _lastLangBase = baseLang(langRaw);
        _setNotice(
          '已确认语言：${langDisplay(activeLang)}（$pct%），持续识别中',
          kind: NoticeKind.info,
        );
        break;
      case 'unsupported':
        _setNotice(
          '听上去像 ${langDisplay(langRaw)}（$pct%），但当前没有对应模型；继续使用 ${langDisplay(activeLang)}',
          kind: NoticeKind.warning,
        );
        break;
      case 'switchFailed':
        pendingModelFile = null;
        pendingLang = null;
        _setNotice(
          '切换到 ${langDisplay(langRaw)} 模型失败：${_friendlyError(ev['message'])}',
          kind: NoticeKind.error,
        );
        break;
      case 'detectingFile':
        _setNotice('正在识别音频中的语言…', kind: NoticeKind.loading);
        break;
      case 'transcribing':
        pendingModelFile = null;
        pendingLang = null;
        if (file.isNotEmpty) activeModelFile = file;
        activeLang = resolveModelLang(
          modelByFile(activeModelFile),
          langRaw,
          prefs: variantPrefs,
        );
        final sure = ev['sure'] == true;
        if (sure) {
          _lastLangBase = baseLang(langRaw);
          _setNotice(
            '正在转写 · ${langDisplay(activeLang)}（$pct%）',
            kind: NoticeKind.loading,
          );
        } else if (p > 0) {
          _setNotice(
            '语言判断把握不大，使用最接近的 ${langDisplay(activeLang)}（$pct%）转写中…',
            kind: NoticeKind.loading,
          );
        } else {
          _setNotice(
            '正在转写 · ${langDisplay(activeLang)}',
            kind: NoticeKind.loading,
          );
        }
        break;
      case 'micFallbackFailed':
        _setNotice(
          '麦克风没有声音，请检查权限后重试：${ev['message']}',
          kind: NoticeKind.warning,
        );
        break;
      default:
        break;
    }
  }

  void _onAudioReady(Map<String, dynamic> ev) {
    duration = _asDouble(ev['duration'], 0);
    position = 0;
    isPlaying = false;
    audioAvailable = duration > 0.05;
    liveLevel = 0;
    fileProgress = null;
    pendingModelFile = null;
    pendingLang = null;
    final source = (ev['source'] ?? '').toString();
    if (source.isNotEmpty) currentSource = source;
    if (lines.isNotEmpty) {
      activeLineIndex = 0;
      activeWordId = null;
    } else {
      activeLineIndex = -1;
      activeWordId = null;
    }
    _safeNotify();
  }

  void _beginFile(String name) {
    _titleDebounce?.cancel();
    _nextWordId = 1;
    currentMeetingId = _newId();
    createdAt = DateTime.now().millisecondsSinceEpoch;
    title = _titleFromFilename(name);
    mode = MeetingMode.transcribing;
    transcribing = true;
    processing = false;
    recording = false;
    words = <TranscriptWord>[];
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    lines = <LyricLine>[];
    activeLineIndex = -1;
    activeWordId = null;
    duration = 0;
    position = 0;
    isPlaying = false;
    audioAvailable = false;
    fileProgress = 0;
    liveLevel = 0;
    lidTop = <LidCandidate>[];
    lidConfidence = null;
    lidSpeechSec = null;
    lidSure = false;
    pendingModelFile = null;
    pendingLang = null;
    currentSource = 'file';
    notice = '正在解码音频文件…';
    noticeKind = NoticeKind.loading;
    noticeProgress = null;
    _safeNotify();
  }

  void _onFileDone(double rtf) {
    transcribing = false;
    processing = false;
    fileProgress = null;
    if (mode == MeetingMode.transcribing) mode = MeetingMode.ready;
    position = 0;
    isPlaying = false;
    activeLineIndex = lines.isEmpty ? -1 : 0;
    activeWordId = null;
    if (words.isEmpty) {
      _setNotice(
        '没有从这段音频里识别到清晰的语音，可在主控条点击重新识别再试',
        kind: NoticeKind.warning,
      );
      unawaited(_saveCurrentMeeting(includeAudio: true));
      return;
    }
    final speed = rtf > 0 ? ' · ${(1 / rtf).toStringAsFixed(1)}× 实时速度' : '';
    _setNotice(
      '转写完成 · ${langDisplay(activeLang)}$speed，点击文字或滚动歌词即可定位回放',
      kind: NoticeKind.success,
    );
    unawaited(_saveCurrentMeeting(includeAudio: true));
  }

  void _onStopped() {
    if (mode != MeetingMode.recording) {
      // A late final pass after an auto language switch: persist the refreshed transcript.
      if (mode == MeetingMode.ready &&
          currentMeetingId != null &&
          words.isNotEmpty) {
        unawaited(_saveCurrentMeeting(includeAudio: true));
      }
      return;
    }
    recording = false;
    recordingPaused = false;
    _persistTimer?.cancel();
    processing = false;
    mode = MeetingMode.ready;
    liveLevel = 0;
    position = 0;
    isPlaying = false;
    activeLineIndex = lines.isEmpty ? -1 : 0;
    activeWordId = null;
    if (words.isEmpty) {
      _setNotice('没有听到清晰的语音，音频已保存，可稍后重新识别', kind: NoticeKind.warning);
      unawaited(_saveCurrentMeeting(includeAudio: true));
      return;
    }
    if (noticeKind != NoticeKind.success) {
      notice = '已停止 · 全文已整理完成，点击文字或滚动歌词即可定位回放';
      noticeKind = NoticeKind.success;
      noticeProgress = null;
    }
    _safeNotify();
    unawaited(_saveCurrentMeeting(includeAudio: true));
  }

  // ---- transcript application ----
  void _applyEvents(
    List rawEvents, {
    required bool reset,
    required bool isFinal,
  }) {
    if (reset) {
      words = <TranscriptWord>[];
      partialOpen = <TranscriptWord>[];
      partialTail = <TranscriptWord>[];
    }
    for (final raw in rawEvents) {
      if (raw is! Map) continue;
      final e = Map<String, dynamic>.from(raw);
      switch (e['type']) {
        case 'commit':
          final ws = _parseEngineWords(e['words'], partial: false);
          if (ws.isNotEmpty) words = [...words, ...ws];
          partialOpen = <TranscriptWord>[];
          partialTail = <TranscriptWord>[];
          _scheduleIncrementalSave(commit: true);
          break;
        case 'replace':
          words = _parseEngineWords(e['words'], partial: false);
          partialOpen = <TranscriptWord>[];
          partialTail = <TranscriptWord>[];
          _scheduleIncrementalSave(commit: true);
          break;
        case 'partial':
          partialOpen = _parseEngineWords(e['open'], partial: true, idBase: 1);
          partialTail = _parseEngineWords(
            e['tail'],
            partial: true,
            idBase: 5000,
          );
          break;
        default:
          break;
      }
    }
    _rebuildLines();
    if (recording || (transcribing && !isPlaying)) {
      _refreshStreamingActive();
    } else if (audioAvailable) {
      _updateActiveFromPosition();
    } else if (lines.isNotEmpty) {
      activeLineIndex = activeLineIndex.clamp(0, lines.length - 1);
    } else {
      activeLineIndex = -1;
      activeWordId = null;
    }
  }

  List<TranscriptWord> _parseEngineWords(
    Object? raw, {
    required bool partial,
    int idBase = 0,
  }) {
    if (raw is! List) return <TranscriptWord>[];
    final out = <TranscriptWord>[];
    var i = 0;
    for (final item in raw) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final text = (m['text'] ?? '').toString();
      if (text.isEmpty) continue;
      final id = partial ? -(idBase + i + 1) : _nextWordId++;
      out.add(
        TranscriptWord(
          id: id,
          text: text,
          start: _asDouble(m['start'], 0),
          end: _asDouble(m['end'], 0),
          join: m['join'] == true,
        ),
      );
      i++;
    }
    return out;
  }

  void _rebuildLines() {
    lines = buildLyricLines(words, liveWords: [...partialOpen, ...partialTail]);
  }

  void _refreshStreamingActive() {
    if (lines.isEmpty) {
      activeLineIndex = -1;
      activeWordId = null;
      return;
    }
    activeLineIndex = lines.length - 1;
    if (hasLive) {
      activeWordId = null; // the live line highlights its own last word
    } else {
      final last = lines.last;
      activeWordId = last.words.isEmpty ? null : last.words.last.id;
    }
  }

  void _updateActiveFromPosition() {
    if (lines.isEmpty) {
      activeLineIndex = -1;
      activeWordId = null;
      return;
    }
    activeLineIndex = activeLineIndexAt(lines, position);
    activeWordId = activeWordIdAt(lines, position);
  }

  void _applyAudioState(Map<String, dynamic> st, {bool notify = false}) {
    final t = _asDouble(st['time'], position);
    final d = _asDouble(st['duration'], duration);
    final playing = st['playing'] == true;
    var changed = false;
    if (d > 0 && (d - duration).abs() > 0.12) {
      duration = d;
      changed = true;
    }
    if ((t - position).abs() > 0.008) {
      position = t.clamp(0.0, duration > 0 ? duration : t).toDouble();
      changed = true;
    }
    if (playing != isPlaying) {
      isPlaying = playing;
      changed = true;
    }
    if (changed) {
      _updateActiveFromPosition();
    }
    if (notify && changed) _safeNotify();
  }

  // ---- recording actions ----
  String _pickAutoStartLang() {
    final model = kModelForLanguage[_lastLangBase];
    if (model != null && loadedModels.contains(model.file)) {
      return _lastLangBase;
    }
    return 'zh';
  }

  void _startPersistTimer() {
    _persistTimer?.cancel();
    _lastPersistAt = DateTime.now();
    _persistTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (recording && currentMeetingId != null) {
        unawaited(_saveCurrentMeeting(includeAudio: false));
      }
    });
  }

  /// Throttled incremental persistence so text survives power loss mid-recording.
  void _scheduleIncrementalSave({bool commit = false}) {
    if (!recording || currentMeetingId == null) return;
    final now = DateTime.now();
    if (commit) {
      if (_lastCommitSaveAt != null &&
          now.difference(_lastCommitSaveAt!).inMilliseconds < 400) {
        return;
      }
      _lastCommitSaveAt = now;
    } else {
      if (_lastPersistAt != null &&
          now.difference(_lastPersistAt!).inSeconds < 3) {
        return;
      }
    }
    _lastPersistAt = now;
    unawaited(_saveCurrentMeeting(includeAudio: false));
  }

  Future<void> startRecording() async {
    if (phase != EnginePhase.ready || recording || processing || transcribing) {
      return;
    }
    _titleDebounce?.cancel();
    final startLang = autoDetect ? _pickAutoStartLang() : selectedLang;
    final model = autoDetect
        ? (kModelForLanguage[baseLang(startLang)] ?? selectedModel)
        : selectedModel;
    final lang = resolveModelLang(model, startLang, prefs: variantPrefs);
    final id = _newId();
    _nextWordId = 1;
    currentMeetingId = id;
    createdAt = DateTime.now().millisecondsSinceEpoch;
    title = _defaultTitle();
    mode = MeetingMode.recording;
    recording = true;
    recordingPaused = false;
    processing = false;
    transcribing = false;
    audioAvailable = false;
    isPlaying = false;
    position = 0;
    duration = 0;
    _resetRate();
    liveLevel = 0;
    fileProgress = null;
    words = <TranscriptWord>[];
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    lines = <LyricLine>[];
    activeLineIndex = -1;
    activeWordId = null;
    lidTop = <LidCandidate>[];
    lidConfidence = null;
    lidSpeechSec = null;
    lidMinP = null;
    lidSure = false;
    activeModelFile = model.file;
    activeLang = lang;
    pendingModelFile = null;
    pendingLang = null;
    currentSource = 'recording';
    notice = autoDetect
        ? '正在聆听 · 自动识别语言（${langDisplay(lang)} 起步）'
        : '正在聆听 · ${langDisplay(lang)}';
    noticeKind = NoticeKind.info;
    noticeProgress = null;
    _safeNotify();
    // Persist the meeting immediately on the first tap, before the native
    // microphone starts, so it is visible even if capture fails or power is lost.
    await _saveCurrentMeeting(includeAudio: false);
    try {
      await _engine.startRecording(
        file: model.file,
        lang: lang,
        auto: autoDetect,
        meetingId: id,
      );
      await _saveCurrentMeeting(includeAudio: true);
      _startPersistTimer();
    } catch (e) {
      _persistTimer?.cancel();
      if (!recording) return;
      recording = false;
      recordingPaused = false;
      mode = MeetingMode.ready;
      currentSource = null;
      await _saveCurrentMeeting(includeAudio: false);
      _setNotice(_friendlyError(e), kind: NoticeKind.error);
    }
  }

  /// Continues recording an existing (interrupted or finished) meeting instead
  /// of creating a new fragment, appending both audio and transcript timeline.
  Future<void> continueRecording({MeetingRecord? record}) async {
    if (phase != EnginePhase.ready || busy) return;
    if (record != null) {
      await loadMeeting(record);
    }
    final id = currentMeetingId;
    if (id == null || createdAt == null || mode != MeetingMode.ready) return;
    if (!audioAvailable) {
      _setNotice('该会议没有保存音频，无法续录', kind: NoticeKind.warning);
      return;
    }
    _titleDebounce?.cancel();
    final existingDuration = duration;
    for (final w in words) {
      if (w.id >= _nextWordId) _nextWordId = w.id + 1;
    }
    mode = MeetingMode.recording;
    recording = true;
    recordingPaused = false;
    processing = false;
    transcribing = false;
    audioAvailable = false;
    isPlaying = false;
    position = existingDuration;
    duration = existingDuration;
    _resetRate();
    liveLevel = 0;
    fileProgress = null;
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    activeLineIndex = lines.isEmpty ? -1 : lines.length - 1;
    activeWordId = null;
    lidTop = <LidCandidate>[];
    lidConfidence = null;
    lidSpeechSec = null;
    lidMinP = null;
    lidSure = false;
    pendingModelFile = null;
    pendingLang = null;
    currentSource = 'recording';
    notice = '已续录「$titleOrDefault」· ${langDisplay(activeLang)}';
    noticeKind = NoticeKind.info;
    noticeProgress = null;
    _safeNotify();
    try {
      await _engine.startRecording(
        file: activeModelFile,
        lang: activeLang,
        auto: false,
        meetingId: id,
        append: true,
        startOffset: existingDuration,
      );
      await _saveCurrentMeeting(includeAudio: true);
      _startPersistTimer();
    } catch (e) {
      _persistTimer?.cancel();
      if (!recording) return;
      recording = false;
      mode = MeetingMode.ready;
      audioAvailable = true;
      _setNotice('续录失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  Future<void> pauseRecording() async {
    if (!recording || recordingPaused) return;
    try {
      await _engine.pauseRecording();
      recordingPaused = true;
      liveLevel = 0;
      _setNotice(
        '录音已暂停 · 音频与文稿已保存，点击继续可接着录',
        kind: NoticeKind.info,
      );
    } catch (e) {
      _setNotice('暂停录音失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  Future<void> resumeRecording() async {
    if (!recording || !recordingPaused) return;
    try {
      await _engine.resumeRecording();
      recordingPaused = false;
      _setNotice('已继续录音 · 实时转写', kind: NoticeKind.info);
    } catch (e) {
      _setNotice('继续录音失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  Future<void> stopRecording() async {
    if (!recording) return;
    recording = false;
    recordingPaused = false;
    _persistTimer?.cancel();
    processing = true;
    liveLevel = 0;
    notice = '正在整理全文…';
    noticeKind = NoticeKind.loading;
    noticeProgress = null;
    _safeNotify();
    try {
      await _engine.stopRecording();
    } catch (e) {
      processing = false;
      _setNotice('停止录音时出错：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  // ---- playback actions ----
  Future<void> togglePlay() async {
    if (!audioAvailable || recording) return;
    if (isPlaying) {
      final st = await _engine.audioPause();
      _applyAudioState(st);
      _safeNotify();
    } else {
      try {
        final st = await _engine.audioPlay();
        _applyAudioState(st);
        if (st['error'] != null) {
          _setNotice('无法播放音频：${st['error']}', kind: NoticeKind.warning);
        } else {
          _safeNotify();
        }
      } catch (e) {
        _setNotice('无法播放音频：${_friendlyError(e)}', kind: NoticeKind.warning);
      }
    }
  }

  Future<void> seekTo(double seconds, {bool? play}) async {
    if (!audioAvailable) return;
    final maxT = duration > 0
        ? (duration - 0.02).clamp(0.0, duration)
        : seconds;
    final target = seconds.clamp(0.0, maxT).toDouble();
    try {
      await _engine.audioSeek(target);
      position = target;
      _updateActiveFromPosition();
      final shouldPlay = play ?? isPlaying;
      if (shouldPlay) {
        final ps = await _engine.audioPlay();
        _applyAudioState(ps);
        if (ps['error'] != null) {
          notice = '无法播放音频：${ps['error']}';
          noticeKind = NoticeKind.warning;
        }
      } else {
        final ps = await _engine.audioPause();
        _applyAudioState(ps);
      }
    } catch (e) {
      _setNotice('定位播放位置失败：${_friendlyError(e)}', kind: NoticeKind.warning);
      return;
    }
    _safeNotify();
  }

  void _resetRate() {
    rate = 1.0;
    unawaited(_engine.audioSetRate(1.0));
  }

  Future<void> cycleRate() async {
    final idx = kPlaybackRates.indexOf(rate);
    final next = kPlaybackRates[(idx + 1) % kPlaybackRates.length];
    rate = next;
    final st = await _engine.audioSetRate(next);
    _applyAudioState(st);
    _safeNotify();
  }

  // ---- import ----
  Future<void> importAudio() async {
    if (phase != EnginePhase.ready || busy) return;
    final file = selectedModel.file;
    final lang = resolveModelLang(
      selectedModel,
      selectedLang,
      prefs: variantPrefs,
    );
    try {
      final res = await _engine.pickAudioFile(
        auto: autoDetect,
        file: file,
        lang: lang,
      );
      if (res['cancelled'] == true) return;
      final err = res['error'];
      if (err != null) {
        _abortImport(err.toString());
        return;
      }
      if (res['needsChoice'] == true) {
        if (currentMeetingId == null || mode == MeetingMode.empty) {
          _beginFile((res['name'] ?? '导入的音频').toString());
        }
        final rawLyrics = res['lyrics'];
        final lyricLines = <EmbeddedLyricLine>[];
        if (rawLyrics is List) {
          for (final item in rawLyrics) {
            if (item is! Map) continue;
            final text = (item['text'] ?? '').toString().trim();
            if (text.isEmpty) continue;
            final start = _asDouble(item['start'], 0);
            lyricLines.add(
              EmbeddedLyricLine(
                start: start.isFinite && start >= 0 ? start : 0,
                text: text,
              ),
            );
          }
        }
        if (lyricLines.isEmpty) {
          final tRes = await _engine.transcribeImportedAudio(
            auto: autoDetect,
            file: file,
            lang: lang,
          );
          _applyImportTranscribeResult(tRes);
          return;
        }
        final resDuration = _asDouble(res['duration'], duration);
        final info = ImportLyricsInfo(
          fileName: (res['name'] ?? '导入的音频').toString(),
          title: res['title']?.toString(),
          lineCount: lyricLines.length,
          duration: resDuration,
        );
        final prompt = importLyricsPrompt;
        final choice = prompt == null
            ? ImportChoice.lyrics
            : await prompt(info);
        if (choice == null) {
          await _discardImport();
          return;
        }
        if (choice == ImportChoice.lyrics) {
          _applyImportLyrics(
            lyricLines,
            resDuration,
            title: res['title']?.toString(),
          );
          final f = (res['file'] ?? '').toString();
          if (f.isNotEmpty) activeModelFile = f;
          final l = (res['lang'] ?? '').toString();
          if (l.isNotEmpty) {
            activeLang = resolveModelLang(
              modelByFile(activeModelFile),
              l,
              prefs: variantPrefs,
            );
          }
          _safeNotify();
          unawaited(_saveCurrentMeeting(includeAudio: true));
          return;
        }
        _setNotice('正在重新识别语音中的文本…', kind: NoticeKind.loading);
        final tRes = await _engine.transcribeImportedAudio(
          auto: autoDetect,
          file: file,
          lang: lang,
        );
        _applyImportTranscribeResult(tRes);
        return;
      }
      final f = (res['file'] ?? '').toString();
      if (f.isNotEmpty) activeModelFile = f;
      final l = (res['lang'] ?? '').toString();
      if (l.isNotEmpty) {
        activeLang = resolveModelLang(
          modelByFile(activeModelFile),
          l,
          prefs: variantPrefs,
        );
      }
      _safeNotify();
    } catch (e) {
      _abortImport(_friendlyError(e));
    }
  }

  void _applyImportTranscribeResult(Map<String, dynamic> res) {
    final err = res['error'];
    if (err != null) {
      _abortImport(err.toString());
      return;
    }
    final f = (res['file'] ?? '').toString();
    if (f.isNotEmpty) activeModelFile = f;
    final l = (res['lang'] ?? '').toString();
    if (l.isNotEmpty) {
      activeLang = resolveModelLang(
        modelByFile(activeModelFile),
        l,
        prefs: variantPrefs,
      );
    }
    _safeNotify();
  }

  void _abortImport(String message) {
    transcribing = false;
    processing = false;
    fileProgress = null;
    if (mode == MeetingMode.transcribing && words.isEmpty) {
      mode = MeetingMode.empty;
      currentMeetingId = null;
      createdAt = null;
      title = _defaultTitle();
      duration = 0;
      position = 0;
      audioAvailable = false;
      currentSource = null;
    }
    _setNotice('无法导入：${_friendlyError(message)}', kind: NoticeKind.error);
  }

  Future<void> _discardImport() async {
    try {
      await _engine.clearAudio();
    } catch (_) {}
    _titleDebounce?.cancel();
    currentMeetingId = null;
    createdAt = null;
    title = _defaultTitle();
    mode = MeetingMode.empty;
    recording = false;
    transcribing = false;
    processing = false;
    audioAvailable = false;
    isPlaying = false;
    duration = 0;
    position = 0;
    fileProgress = null;
    words = <TranscriptWord>[];
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    lines = <LyricLine>[];
    activeLineIndex = -1;
    activeWordId = null;
    currentSource = null;
    notice = null;
    noticeProgress = null;
    _safeNotify();
  }

  void _applyImportLyrics(
    List<EmbeddedLyricLine> rawLines,
    double dur, {
    String? title,
  }) {
    _titleDebounce?.cancel();
    final sorted = [...rawLines]..sort((a, b) => a.start.compareTo(b.start));
    final cleanTitle = title?.trim() ?? '';
    if (cleanTitle.isNotEmpty) this.title = cleanTitle;
    _nextWordId = 1;
    final ws = <TranscriptWord>[];
    for (var i = 0; i < sorted.length; i++) {
      final line = sorted[i];
      var start = line.start.isFinite ? line.start : 0.0;
      if (start < 0) start = 0;
      if (dur > 0 && start > dur) start = dur;
      var end = i + 1 < sorted.length ? sorted[i + 1].start : dur;
      if (!end.isFinite || end <= start) end = start + 1.0;
      if (dur > 0 && end > dur) end = dur;
      if (end <= start) end = start + 0.1;
      final text = i == sorted.length - 1
          ? line.text
          : '${line.text}\n';
      ws.add(
        TranscriptWord(
          id: _nextWordId++,
          text: text,
          start: start,
          end: end,
          join: false,
        ),
      );
    }
    words = ws;
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    _rebuildLines();
    activeLineIndex = lines.isEmpty ? -1 : 0;
    activeWordId = null;
    duration = dur;
    position = 0;
    isPlaying = false;
    audioAvailable = dur > 0.05;
    transcribing = false;
    processing = false;
    fileProgress = null;
    mode = MeetingMode.ready;
    currentSource = 'file';
    pendingModelFile = null;
    pendingLang = null;
    notice = '已导入内嵌歌词 · ${sorted.length} 行，可直接播放、导出或重新识别语音';
    noticeKind = NoticeKind.success;
    noticeProgress = null;
  }

  /// Re-runs speech recognition on the current meeting audio, replacing words.
  Future<void> retranscribeCurrent() async {
    if (phase != EnginePhase.ready || busy) return;
    if (!audioAvailable) {
      _setNotice('这段会议没有可用的音频，无法重新识别', kind: NoticeKind.warning);
      return;
    }
    _titleDebounce?.cancel();
    transcribing = true;
    processing = false;
    fileProgress = 0;
    notice = '正在重新识别语音中的文本…';
    noticeKind = NoticeKind.loading;
    noticeProgress = null;
    _safeNotify();
    try {
      final res = await _engine.retranscribeCurrent(lang: activeLang);
      final err = res['error'];
      if (err != null) {
        transcribing = false;
        fileProgress = null;
        _setNotice('重新识别失败：${_friendlyError(err)}', kind: NoticeKind.error);
        return;
      }
      final dur = _asDouble(res['duration'], duration);
      if (dur > 0) duration = dur;
      _nextWordId = 1;
      final ws = _parseEngineWords(res['words'], partial: false);
      words = ws;
      partialOpen = <TranscriptWord>[];
      partialTail = <TranscriptWord>[];
      transcribing = false;
      processing = false;
      fileProgress = null;
      mode = MeetingMode.ready;
      position = 0;
      activeLineIndex = -1;
      activeWordId = null;
      _rebuildLines();
      activeLineIndex = lines.isEmpty ? -1 : 0;
      notice = ws.isEmpty
          ? '重新识别完成，但没有识别到清晰语音'
          : '已重新识别语音文本 · ${langDisplay(activeLang)}';
      noticeKind = ws.isEmpty ? NoticeKind.warning : NoticeKind.success;
      noticeProgress = null;
      _safeNotify();
      unawaited(_saveCurrentMeeting(includeAudio: true));
    } catch (e) {
      transcribing = false;
      fileProgress = null;
      _setNotice('重新识别失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  // ---- meeting management ----
  Future<void> newMeeting() async {
    if (busy) return;
    _titleDebounce?.cancel();
    try {
      await _engine.clearAudio();
    } catch (_) {}
    currentMeetingId = null;
    createdAt = null;
    title = _defaultTitle();
    mode = MeetingMode.empty;
    recording = false;
    recordingPaused = false;
    _persistTimer?.cancel();
    processing = false;
    transcribing = false;
    audioAvailable = false;
    isPlaying = false;
    position = 0;
    duration = 0;
    _resetRate();
    liveLevel = 0;
    fileProgress = null;
    words = <TranscriptWord>[];
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    lines = <LyricLine>[];
    activeLineIndex = -1;
    activeWordId = null;
    lidTop = <LidCandidate>[];
    lidConfidence = null;
    lidSpeechSec = null;
    lidSure = false;
    pendingModelFile = null;
    pendingLang = null;
    currentSource = null;
    notice = null;
    noticeProgress = null;
    _nextWordId = 1;
    if (!autoDetect) {
      activeModelFile = selectedModel.file;
      activeLang = resolveModelLang(
        selectedModel,
        selectedLang,
        prefs: variantPrefs,
      );
    }
    _safeNotify();
  }

  Future<void> loadMeeting(MeetingRecord record) async {
    if (busy) return;
    _titleDebounce?.cancel();
    try {
      await _engine.cancelPending();
    } catch (_) {}
    _nextWordId = 1;
    for (final w in record.words) {
      if (w.id >= _nextWordId) _nextWordId = w.id + 1;
    }
    currentMeetingId = record.id;
    createdAt = record.createdAt;
    title = record.title;
    mode = MeetingMode.ready;
    recording = false;
    processing = false;
    transcribing = false;
    duration = record.duration;
    position = 0;
    _resetRate();
    isPlaying = false;
    audioAvailable = false;
    liveLevel = 0;
    fileProgress = null;
    words = List<TranscriptWord>.from(record.words);
    partialOpen = <TranscriptWord>[];
    partialTail = <TranscriptWord>[];
    _rebuildLines();
    activeLineIndex = lines.isEmpty ? -1 : 0;
    activeWordId = null;
    activeModelFile = record.modelFile;
    activeLang = record.lang;
    _lastLangBase = baseLang(record.lang);
    lidTop = <LidCandidate>[];
    lidConfidence = null;
    lidSpeechSec = null;
    lidSure = false;
    pendingModelFile = null;
    pendingLang = null;
    currentSource = 'history';
    notice = null;
    noticeProgress = null;
    _safeNotify();
    try {
      final res = await _engine.openHistoryAudio(record.id, record.duration);
      final url = res['url']?.toString() ?? '';
      final ok = res['ok'] == true || url.isNotEmpty;
      if (ok) {
        audioAvailable = true;
        final d = _asDouble(res['duration'], duration);
        if (d > 0.05) duration = d;
      } else {
        notice = '这段会议没有保存音频，仅可查看文字';
        noticeKind = NoticeKind.warning;
      }
      _safeNotify();
    } catch (_) {
      notice = '这段会议没有保存音频，仅可查看文字';
      noticeKind = NoticeKind.warning;
      _safeNotify();
    }
  }

  Future<void> deleteMeeting(String id) async {
    if (busy) return;
    try {
      final raw = await _engine.deleteHistory(id);
      history = raw.map(MeetingRecord.fromJson).toList();
      if (id == currentMeetingId) {
        await newMeeting();
      } else {
        _safeNotify();
      }
    } catch (e) {
      _setNotice('删除失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  void updateTitle(String value) {
    title = value;
    _safeNotify();
    _titleDebounce?.cancel();
    _titleDebounce = Timer(const Duration(milliseconds: 650), () {
      if (currentMeetingId != null &&
          !recording &&
          !processing &&
          !transcribing &&
          mode == MeetingMode.ready) {
        unawaited(_saveCurrentMeeting(includeAudio: false));
      }
    });
  }

  /// Serializes saves so incremental writes cannot overwrite each other.
  Future<void> _saveCurrentMeeting({required bool includeAudio}) {
    final task = _saveChain.catchError((_) {}).then(
      (_) => _saveCurrentMeetingNow(includeAudio: includeAudio),
    );
    _saveChain = task.catchError((_) {});
    return task;
  }

  Future<void> _saveCurrentMeetingNow({required bool includeAudio}) async {
    final id = currentMeetingId;
    final created = createdAt;
    if (id == null || created == null) return;
    final rec = MeetingRecord(
      id: id,
      title: titleOrDefault,
      createdAt: created,
      duration: duration,
      lang: activeLang,
      modelFile: activeModelFile,
      words: List<TranscriptWord>.from(words),
      hasAudio: audioAvailable || currentSource == 'recording',
    );
    try {
      final raw = await _engine.saveHistory(rec.toJson(), includeAudio);
      history = raw.map(MeetingRecord.fromJson).toList();
      _historySaveErrorShown = false;
      _safeNotify();
    } catch (e) {
      debugPrint('save history failed: $e');
      if (!_historySaveErrorShown && !_disposed) {
        _historySaveErrorShown = true;
        _setNotice(
          '会议自动保存失败：${_friendlyError(e)}',
          kind: NoticeKind.error,
        );
      }
    }
  }

  // ---- model actions ----
  Future<void> setAutoDetect(bool value) async {
    if (busy) {
      _setNotice('录音或转写进行中，暂时不能切换识别模式', kind: NoticeKind.warning);
      return;
    }
    autoDetect = value;
    if (!value) {
      final model = activeModel ?? selectedModel;
      selectedModelId = model.id;
      selectedLang = resolveModelLang(model, activeLang, prefs: variantPrefs);
      activeModelFile = model.file;
      activeLang = selectedLang;
      notice = '已切换为手动模式：${langDisplay(selectedLang)} · ${model.name}';
      noticeKind = NoticeKind.info;
    } else {
      notice = '已开启自动语言识别：开始说话约 1 秒后自动判断语言，并调用对应模型';
      noticeKind = NoticeKind.info;
    }
    noticeProgress = null;
    pendingModelFile = null;
    pendingLang = null;
    _safeNotify();
  }

  /// Downloads (if needed) and hot-loads [model]. When [makeCurrent] is true and the app is
  /// idle, the model becomes the manually selected one; during a recording it is only hot-loaded.
  Future<void> loadModel(ModelInfo model, {bool makeCurrent = false}) async {
    try {
      if (!loadedModels.contains(model.file)) {
        notice = model.bundled
            ? '正在加载「${model.name}」…'
            : '正在下载并加载「${model.name}」…';
        noticeKind = NoticeKind.loading;
        noticeProgress = null;
        _safeNotify();
        await _engine.ensureModel(model.file);
      }
      loadedModels = {...loadedModels, model.file};
      if (makeCurrent) {
        if (busy) {
          _setNotice(
            '「${model.name}」已热加载，将在本次录音或转写结束后生效',
            kind: NoticeKind.success,
          );
          return;
        }
        _applyManualSelection(model, _preferredLang(model));
        _setNotice(
          '已切换到 ${langDisplay(selectedLang)} · ${model.name}',
          kind: NoticeKind.success,
        );
      } else {
        _setNotice(
          autoDetect
              ? '「${model.name}」已热加载，自动识别到对应语言时会直接调用'
              : '「${model.name}」已热加载，可随时切换使用',
          kind: NoticeKind.success,
        );
      }
    } catch (e) {
      _setNotice(
        '加载「${model.name}」失败：${_friendlyError(e)}',
        kind: NoticeKind.error,
      );
    }
  }

  Future<void> selectManualModel(ModelInfo model) async {
    if (busy) {
      _setNotice('录音或转写进行中，结束后再切换模型', kind: NoticeKind.warning);
      return;
    }
    if (!loadedModels.contains(model.file)) {
      await loadModel(model, makeCurrent: true);
      return;
    }
    _applyManualSelection(model, _preferredLang(model));
    _setNotice(
      '已切换到 ${langDisplay(selectedLang)} · ${model.name}',
      kind: NoticeKind.success,
    );
  }

  void selectManualLanguage(String lang) {
    if (busy) {
      _setNotice('录音或转写进行中，结束后再切换语言', kind: NoticeKind.warning);
      return;
    }
    final model = activeModel ?? selectedModel;
    autoDetect = false;
    selectedModelId = model.id;
    selectedLang = resolveModelLang(model, lang, prefs: variantPrefs);
    activeModelFile = model.file;
    activeLang = selectedLang;
    variantPrefs[baseLang(selectedLang)] = selectedLang;
    _lastLangBase = baseLang(selectedLang);
    _setNotice(
      '已选择 ${langDisplay(selectedLang)} · ${model.name}',
      kind: NoticeKind.info,
    );
  }

  void _applyManualSelection(ModelInfo model, String lang) {
    autoDetect = false;
    selectedModelId = model.id;
    selectedLang = resolveModelLang(model, lang, prefs: variantPrefs);
    activeModelFile = model.file;
    activeLang = selectedLang;
    variantPrefs[baseLang(selectedLang)] = selectedLang;
    _lastLangBase = baseLang(selectedLang);
    pendingModelFile = null;
    pendingLang = null;
  }

  String _preferredLang(ModelInfo model) {
    final pref = variantPrefs[baseLang(model.langs.first)];
    if (pref != null && model.langs.contains(pref)) return pref;
    return model.langs.first;
  }

  Future<void> removeCachedModel(ModelInfo model) async {
    if (model.bundled) return;
    try {
      final res = await _engine.deleteCachedModel(model.file);
      cachedModels = _stringSet(res['cached']);
      loadedModels = _stringSet(res['loaded']);
      _setNotice('已清除「${model.name}」的离线缓存', kind: NoticeKind.info);
    } catch (e) {
      _setNotice('清除缓存失败：${_friendlyError(e)}', kind: NoticeKind.error);
    }
  }

  // ---- native exports & view mode ----
  NativeEngineBridge? get nativeBridge =>
      _engine is NativeEngineBridge ? _engine : null;

  void setViewMode(ViewMode mode) {
    if (viewMode == mode) return;
    viewMode = mode;
    viewModeNotifier.value = mode;
    _safeNotify();
  }

  MeetingRecord currentRecord() => MeetingRecord(
    id: currentMeetingId ?? 'preview',
    title: titleOrDefault,
    createdAt: createdAt ?? DateTime.now().millisecondsSinceEpoch,
    duration: duration,
    lang: activeLang,
    modelFile: activeModelFile,
    words: List.unmodifiable(words),
    hasAudio: audioAvailable,
  );

  Future<bool> exportDocument(
    String format, {
    bool includeTimestamps = true,
    bool includeMeta = true,
    ExportDestination destination = ExportDestination.picker,
  }) async {
    final bridge = nativeBridge;
    if (bridge == null || words.isEmpty) return false;
    return bridge.exportDocument(
      currentRecord(),
      format: format,
      includeTimestamps: includeTimestamps,
      includeMeta: includeMeta,
      destination: destination,
    );
  }

  Future<bool> exportLyricsMp3({
    ExportDestination destination = ExportDestination.picker,
  }) async {
    final bridge = nativeBridge;
    if (bridge == null || words.isEmpty || !audioAvailable) return false;
    return bridge.exportLyricsMp3(
      currentRecord(),
      destination: destination,
    );
  }

  // ---- export ----
  Future<void> exportText() async {
    if (words.isEmpty) return;
    final b = StringBuffer()
      ..writeln(titleOrDefault)
      ..writeln(
        '${_formatDate(createdAt)} · ${langDisplay(activeLang)} · ${formatDuration(duration)}',
      )
      ..writeln()
      ..writeln(plainText);
    final safe = titleOrDefault.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    await _engine.downloadText('$safe.txt', b.toString());
    _setNotice('已导出文字稿「$safe.txt」', kind: NoticeKind.success);
  }

  Future<void> exportAudio() async {
    if (!audioAvailable) return;
    final ok = await _engine.downloadCurrentAudio();
    if (ok) {
      _setNotice('已导出当前会议音频', kind: NoticeKind.success);
    } else {
      _setNotice('当前没有可导出的音频', kind: NoticeKind.warning);
    }
  }

  // ---- helpers ----
  static Set<String> _stringSet(Object? value) {
    if (value is List) return value.map((e) => e.toString()).toSet();
    return <String>{};
  }

  static double _asDouble(Object? value, double fallback) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  static String _friendlyError(Object? e) {
    if (e is PlatformException) {
      final m = e.message?.trim();
      if (m != null && m.isNotEmpty) return m;
      return e.code;
    }
    var s = (e ?? '未知错误').toString();
    while (true) {
      if (s.startsWith('Error: ')) {
        s = s.substring(7).trimLeft();
      } else if (s.startsWith('Exception: ')) {
        s = s.substring(11).trimLeft();
      } else {
        break;
      }
    }
    return s;
  }

  String _newId() => 'm${DateTime.now().microsecondsSinceEpoch}';

  String _defaultTitle() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '新会议 · ${now.month}月${now.day}日 $hh:$mm';
  }

  String _titleFromFilename(String name) {
    final base = name.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,6}$'), '').trim();
    return base.isEmpty ? '导入的音频' : base;
  }

  static String _formatDate(int? ms) {
    final d = ms == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(ms);
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.year}年${d.month}月${d.day}日 $hh:$mm';
  }
}
