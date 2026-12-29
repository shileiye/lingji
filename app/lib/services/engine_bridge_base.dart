/// Platform-neutral interface to the native tinyasr engine; tests can inject a fake.
typedef EngineEventHandler = void Function(Map<String, dynamic> event);

abstract class EngineBridge {
  void setEventHandler(EngineEventHandler handler);

  Future<Map<String, dynamic>> init(Map<String, dynamic> options);

  Future<void> ensureModel(String file);

  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
    String? meetingId,
    bool append = false,
    double startOffset = 0,
  });

  Future<void> pauseRecording();
  Future<void> resumeRecording();
  Future<void> stopRecording();

  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  });

  /// Runs language detection + transcription for the currently decoded import.
  Future<Map<String, dynamic>> transcribeImportedAudio({
    required bool auto,
    required String file,
    required String lang,
  });

  /// Re-runs speech recognition on the audio of the current meeting.
  Future<Map<String, dynamic>> retranscribeCurrent({required String lang});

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
