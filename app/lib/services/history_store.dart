import 'dart:convert';
import 'dart:io';

/// Persists the meeting history list to `<directory>/history.json`.
///
/// The returned list from [load] is always a fresh, growable and mutable list so
/// callers can `removeWhere` / `insert` safely (a previous `const []` here made
/// the very first save on a fresh install fail with UnsupportedError).
class MeetingHistoryStore {
  MeetingHistoryStore({
    required this.directory,
    required this.audioFileFor,
  });

  final Directory directory;
  final File Function(String meetingId) audioFileFor;

  File get file => File('${directory.path}/history.json');

  /// Reads the saved history, recovering from a leftover `.tmp` file after a
  /// crash during atomic replacement. Never returns an unmodifiable list.
  List<Map<String, dynamic>> load() {
    final f = file;
    if (f.existsSync()) {
      final parsed = _parseList(f);
      if (parsed != null) return parsed;
    }
    final tmp = File('${f.path}.tmp');
    if (tmp.existsSync()) {
      final parsed = _parseList(tmp);
      if (parsed != null) return parsed;
    }
    return <Map<String, dynamic>>[];
  }

  static List<Map<String, dynamic>>? _parseList(File f) {
    try {
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
      }
    } catch (_) {}
    return null;
  }

  /// Atomically replaces `history.json` (write `.tmp`, then rename).
  void write(List<Map<String, dynamic>> list) {
    final target = file;
    final tmp = File('${target.path}.tmp');
    tmp.parent.createSync(recursive: true);
    final encoded = jsonEncode(list);
    tmp.writeAsStringSync(encoded, flush: true);
    try {
      tmp.renameSync(target.path);
    } catch (_) {
      try {
        if (target.existsSync()) target.deleteSync();
        tmp.renameSync(target.path);
      } catch (_) {
        // Last resort: write directly so data is never silently lost.
        target.writeAsStringSync(encoded, flush: true);
        if (tmp.existsSync()) tmp.deleteSync();
      }
    }
  }

  /// Loads history and reconciles each record's `hasAudio` flag with the audio
  /// file actually present on disk.
  List<Map<String, dynamic>> loadWithAudioState() {
    final list = load();
    var changed = false;
    for (final m in list) {
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final f = audioFileFor(id);
      final exists = f.existsSync() && f.lengthSync() > 44;
      if (exists && m['hasAudio'] != true) {
        m['hasAudio'] = true;
        changed = true;
      } else if (!exists && m['hasAudio'] == true) {
        m['hasAudio'] = false;
        changed = true;
      }
    }
    if (changed) write(list);
    return list;
  }
}
