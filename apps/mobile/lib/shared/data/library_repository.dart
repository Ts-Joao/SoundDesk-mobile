import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Contract for local library persistence.
abstract class LibraryRepository {
  Future<List<Song>> songs();
  Future<List<Playlist>> playlists();
  Future<List<DownloadTask>> downloads();

  Future<void> saveSongs(List<Song> songs) async {}
  Future<void> savePlaylists(List<Playlist> playlists) async {}
  Future<void> saveDownloads(List<DownloadTask> downloads) async {}
}

/// Persistent local library backed by SharedPreferences.
class LocalLibraryRepository implements LibraryRepository {
  static const _songsKey = 'sounddesk_songs_v1';
  static const _playlistsKey = 'sounddesk_playlists_v1';
  static const _downloadsKey = 'sounddesk_downloads_v1';

  final SharedPreferences? _prefs;

  const LocalLibraryRepository({SharedPreferences? prefs}) : _prefs = prefs;

  List<Song> readSongsSync() => _decodeList(_songsKey, Song.fromJson);

  List<Playlist> readPlaylistsSync() =>
      _decodeList(_playlistsKey, Playlist.fromJson);

  List<DownloadTask> readDownloadsSync() =>
      _decodeList(_downloadsKey, DownloadTask.fromJson);

  List<T> _decodeList<T>(
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    final prefs = _prefs;
    if (prefs == null) return const [];
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map<String, dynamic>) fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<Song>> songs() async => readSongsSync();

  @override
  Future<List<Playlist>> playlists() async => readPlaylistsSync();

  @override
  Future<List<DownloadTask>> downloads() async => readDownloadsSync();

  @override
  Future<void> saveSongs(List<Song> songs) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _songsKey,
      jsonEncode([for (final s in songs) s.toJson()]),
    );
  }

  @override
  Future<void> savePlaylists(List<Playlist> playlists) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _playlistsKey,
      jsonEncode([for (final p in playlists) p.toJson()]),
    );
  }

  @override
  Future<void> saveDownloads(List<DownloadTask> downloads) async {
    final prefs = _prefs;
    if (prefs == null) return;
    await prefs.setString(
      _downloadsKey,
      jsonEncode([for (final d in downloads) d.toJson()]),
    );
  }
}
