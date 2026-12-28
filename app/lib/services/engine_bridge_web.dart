import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'engine_bridge_base.dart';

@JS('TinyAsrEngine')
external JSFunction? get _engineCtor;

extension type _JsEngine(JSObject _) implements JSObject {
  external void setEventHandler(JSFunction handler);
  external JSPromise<JSAny?> init(JSAny options);
  external JSPromise<JSAny?> ensureModel(JSString file);
  external JSPromise<JSAny?> startRecording(JSAny options);
  external JSPromise<JSAny?> stopRecording();
  external JSPromise<JSAny?> pickAudioFile(JSAny options);
  external JSPromise<JSAny?> audioPlay();
  external JSAny? audioPause();
  external JSAny? audioSeek(JSNumber seconds);
  external JSAny? audioSetRate(JSNumber rate);
  external JSAny? audioState();
  external void stopPlayback();
  external void clearAudio();
  external void cancelPending();
  external JSPromise<JSAny?> deleteCachedModel(JSString file);
  external JSPromise<JSAny?> listCachedModels();
  external JSPromise<JSAny?> saveHistory(JSAny meeting, JSBoolean includeAudio);
  external JSPromise<JSAny?> listHistory();
  external JSPromise<JSAny?> deleteHistory(JSString id);
  external JSPromise<JSAny?> openHistoryAudio(JSString id, JSNumber duration);
  external JSBoolean downloadCurrentAudio();
  external JSBoolean downloadText(JSString filename, JSString text);
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _asList(Object? value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return <Map<String, dynamic>>[];
}

EngineBridge createEngineBridge() {
  final ctor = _engineCtor;
  if (ctor == null) {
    throw StateError('语音引擎脚本未加载（TinyAsrEngine 不存在）');
  }
  final obj = ctor.callAsConstructor<JSObject>();
  return WebEngineBridge._(_JsEngine(obj));
}

class WebEngineBridge implements EngineBridge {
  WebEngineBridge._(this._engine);

  final _JsEngine _engine;
  EngineEventHandler? _handler;

  @override
  void setEventHandler(EngineEventHandler handler) {
    _handler = handler;
    final callback = ((JSAny? ev) {
      final d = ev.dartify();
      if (d is Map) _handler?.call(Map<String, dynamic>.from(d));
    }).toJS;
    _engine.setEventHandler(callback);
  }

  Future<Map<String, dynamic>> _awaitMap(JSPromise<JSAny?> promise) async {
    final res = await promise.toDart;
    return _asMap(res.dartify());
  }

  Map<String, dynamic> _syncMap(JSAny? value) => _asMap(value.dartify());

  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) =>
      _awaitMap(_engine.init(options.jsify() as JSAny));

  @override
  Future<void> ensureModel(String file) async {
    await _engine.ensureModel(file.toJS).toDart;
  }

  @override
  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
  }) async {
    await _engine
        .startRecording(
          {'file': file, 'lang': lang, 'auto': auto}.jsify() as JSAny,
        )
        .toDart;
  }

  @override
  Future<void> stopRecording() async {
    await _engine.stopRecording().toDart;
  }

  @override
  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    final arg = {'auto': auto, 'file': file, 'lang': lang}.jsify() as JSAny;
    return _awaitMap(_engine.pickAudioFile(arg));
  }

  @override
  Future<Map<String, dynamic>> audioPlay() async {
    final res = await _engine.audioPlay().toDart;
    return _asMap(res.dartify());
  }

  @override
  Future<Map<String, dynamic>> audioPause() async =>
      _syncMap(_engine.audioPause());

  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async =>
      _syncMap(_engine.audioSeek(seconds.toJS));

  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async =>
      _syncMap(_engine.audioSetRate(rate.toJS));

  @override
  Map<String, dynamic> audioState() => _syncMap(_engine.audioState());

  @override
  Future<void> stopPlayback() async => _engine.stopPlayback();

  @override
  Future<void> clearAudio() async => _engine.clearAudio();

  @override
  Future<void> cancelPending() async => _engine.cancelPending();

  @override
  Future<Map<String, dynamic>> deleteCachedModel(String file) async {
    final res = await _engine.deleteCachedModel(file.toJS).toDart;
    return _asMap(res.dartify());
  }

  @override
  Future<Map<String, dynamic>> listCachedModels() async {
    final res = await _engine.listCachedModels().toDart;
    return _asMap(res.dartify());
  }

  @override
  Future<List<Map<String, dynamic>>> listHistory() async {
    final res = await _engine.listHistory().toDart;
    return _asList(res.dartify());
  }

  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async {
    final res = await _engine
        .saveHistory(meeting.jsify() as JSAny, includeAudio.toJS)
        .toDart;
    return _asList(res.dartify());
  }

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async {
    final res = await _engine.deleteHistory(id.toJS).toDart;
    return _asList(res.dartify());
  }

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    final res = await _engine.openHistoryAudio(id.toJS, duration.toJS).toDart;
    return _asMap(res.dartify());
  }

  @override
  Future<bool> downloadCurrentAudio() async =>
      _engine.downloadCurrentAudio().toDart;

  @override
  Future<void> downloadText(String filename, String text) async {
    _engine.downloadText(filename.toJS, text.toJS);
  }
}
