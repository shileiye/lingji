/// Platform-neutral interface to the tinyasr engine. The web build talks to the WASM
/// bridge in `web/engine/tinyasr_engine.js`; tests can inject a fake.
typedef EngineEventHandler = void Function(Map<String, dynamic> event);

abstract class EngineBridge {
  void setEventHandler(EngineEventHandler handler);

  Future<Map<String, dynamic>> init(Map<String, dynamic> options);

  Future<void> ensureModel(String file);

  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
  });

  Future<void> stopRecording();

  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  });

  Future<Map<String, dynamic>> audioPlay();
  Future<Map<String, dynamic>> audioPause();
  Future<Map<String, dynamic>> audioSeek(double seconds);
  Future<Map<String, dynamic>> audioSetRate(double rate);
  Map<String, dynamic> audioState();
  Future<void> stopPlayback();
  Future<void> clearAudio();
  Future<void> cancelPending();

  Future<Map<String, dynamic>> deleteCachedModel(String file);
  Future<Map<String, dynamic>> listCachedModels();

  Future<List<Map<String, dynamic>>> listHistory();
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  );
  Future<List<Map<String, dynamic>>> deleteHistory(String id);
  Future<Map<String, dynamic>> openHistoryAudio(String id, double duration);

  Future<bool> downloadCurrentAudio();
  Future<void> downloadText(String filename, String text);
}
