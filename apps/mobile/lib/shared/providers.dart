import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bg;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';
import 'data/import_repository.dart';
import 'data/library_repository.dart';
import 'data/matching_repository.dart';
import 'data/metadata_repository.dart';
import 'data/search_repository.dart';
import 'models/api_models.dart';
import 'models/models.dart';
import 'services/audio_download_service.dart';

// ---- Persistence & Infra ----
final sharedPreferencesProvider = Provider<SharedPreferences?>((_) => null);

class ApiBaseUrlNotifier extends Notifier<String> {
  static const _prefKey = 'sounddesk_api_base_url';

  @override
  String build() {
    final saved = ref.watch(sharedPreferencesProvider)?.getString(_prefKey);
    if (saved != null && saved.trim().isNotEmpty) {
      return ApiConfig.normalize(saved);
    }
    return ApiConfig.baseUrl;
  }

  String? trySet(String url) {
    final normalized = ApiConfig.normalize(url);
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        uri.host.isEmpty) {
      return 'Informe uma URL válida começando com http:// ou https://';
    }
    state = normalized;
    ref.read(apiClientProvider).setBaseUrl(normalized);
    ref.read(sharedPreferencesProvider)?.setString(_prefKey, normalized);
    return null;
  }
}

final apiBaseUrlProvider =
    NotifierProvider<ApiBaseUrlNotifier, String>(ApiBaseUrlNotifier.new);

final apiClientProvider = Provider<ApiClient>((ref) {
  final savedUrl =
      ref.read(sharedPreferencesProvider)?.getString('sounddesk_api_base_url');
  return ApiClient(baseUrl: savedUrl);
});

final importRepositoryProvider = Provider<ImportRepository>(
  (ref) => ImportRepository(ref.watch(apiClientProvider)),
);

final searchRepositoryProvider = Provider<SearchRepository>(
  (ref) => SearchRepository(ref.watch(apiClientProvider)),
);

final metadataRepositoryProvider = Provider<MetadataRepository>(
  (ref) => MetadataRepository(ref.watch(apiClientProvider)),
);

final matchingRepositoryProvider = Provider<MatchingRepository>(
  (ref) => MatchingRepository(ref.watch(apiClientProvider)),
);

final backgroundDownloaderClientProvider = Provider<BackgroundDownloaderClient>(
  (_) => NativeBackgroundDownloaderClient(),
);

final audioDownloadServiceProvider = Provider<AudioDownloadService>(
  (ref) => AudioDownloadService(
    metadataRepo: ref.watch(metadataRepositoryProvider),
    matchingRepo: ref.watch(matchingRepositoryProvider),
    bgClient: ref.watch(backgroundDownloaderClientProvider),
  ),
);

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LocalLibraryRepository(prefs: ref.watch(sharedPreferencesProvider)),
);

class SongsNotifier extends AsyncNotifier<List<Song>> {
  @override
  FutureOr<List<Song>> build() {
    final repo = ref.watch(libraryRepositoryProvider);
    if (repo is LocalLibraryRepository) {
      return repo.readSongsSync();
    }
    return repo.songs();
  }

  void _persist(List<Song> songs) {
    unawaited(ref.read(libraryRepositoryProvider).saveSongs(songs));
  }

  void addSongs(List<Song> newSongs) {
    final current = state.valueOrNull ?? const [];
    final existingIds = {for (final s in current) s.id};
    final toAdd = [
      for (final s in newSongs)
        if (!existingIds.contains(s.id)) s,
    ];
    if (toAdd.isEmpty) return;
    final next = [...toAdd, ...current];
    state = AsyncData(next);
    _persist(next);
  }

  void markDownloaded(String songId, {String? localPath, String? coverPath}) {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = [
      for (final s in current)
        if (s.id == songId)
          s.copyWith(
            downloaded: true,
            localPath: localPath,
            coverPath: coverPath,
          )
        else
          s,
    ];
    state = AsyncData(next);
    _persist(next);
  }

  void updateFilePaths(
    Map<String, ({String? localPath, String? coverPath})> updates,
  ) {
    final current = state.valueOrNull;
    if (current == null || updates.isEmpty) return;
    final next = [
      for (final s in current)
        if (updates.containsKey(s.id))
          s.copyWith(
            localPath: updates[s.id]!.localPath ?? s.localPath,
            coverPath: updates[s.id]!.coverPath ?? s.coverPath,
          )
        else
          s,
    ];
    state = AsyncData(next);
    _persist(next);
  }

  void removeSong(String songId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final target = current.where((s) => s.id == songId).firstOrNull;
    if (target?.localPath != null && target!.localPath!.isNotEmpty) {
      try {
        final file = File(target.localPath!);
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
    final next = current.where((s) => s.id != songId).toList();
    state = AsyncData(next);
    _persist(next);
    ref.read(playlistsProvider.notifier).removeSongFromAll(songId);
    ref.read(downloadsProvider.notifier).remove('d$songId');
  }
}

final songsProvider =
    AsyncNotifierProvider<SongsNotifier, List<Song>>(SongsNotifier.new);

/// Derived, cached by Riverpod: only recomputes when the song list actually
/// changes, so Library/Albums tab switches don't re-scan the catalog.
final albumsProvider = Provider<List<AlbumInfo>>((ref) {
  final songs = ref.watch(songsProvider).valueOrNull ?? const [];
  final byAlbum = <String, List<Song>>{};
  for (final s in songs) {
    byAlbum.putIfAbsent(s.album, () => []).add(s);
  }
  return [
    for (final e in byAlbum.entries)
      AlbumInfo(name: e.key, artist: e.value.first.artist, songs: e.value),
  ];
});

final artistsProvider = Provider<Map<String, int>>((ref) {
  final songs = ref.watch(songsProvider).valueOrNull ?? const [];
  final map = <String, int>{};
  for (final s in songs) {
    map[s.artist] = (map[s.artist] ?? 0) + 1;
  }
  return map;
});

class AlbumInfo {
  final String name, artist;
  final List<Song> songs;
  const AlbumInfo({
    required this.name,
    required this.artist,
    required this.songs,
  });
}

// ---- Import Controller (API) ----
class ImportResultData {
  final ImportedPlaylist? playlist;
  final ImportedTrack? track;
  final bool savedToLibrary;

  const ImportResultData({
    this.playlist,
    this.track,
    this.savedToLibrary = false,
  });

  ImportResultData copyWith({bool? savedToLibrary}) => ImportResultData(
        playlist: playlist,
        track: track,
        savedToLibrary: savedToLibrary ?? this.savedToLibrary,
      );
}

class ImportController extends AsyncNotifier<ImportResultData?> {
  @override
  FutureOr<ImportResultData?> build() => null;

  Future<void> importUrl(String rawUrl) async {
    final url = rawUrl.trim();
    if (url.isEmpty) return;

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final repo = ref.read(importRepositoryProvider);
      if (_isSingleTrackUrl(url)) {
        final track = await repo.importTrack(url);
        return ImportResultData(track: track);
      }
      final playlist = await repo.importPlaylist(url);
      return ImportResultData(playlist: playlist);
    });
  }

  void saveCurrentToLibrary({required bool downloadMatched}) {
    final current = state.valueOrNull;
    if (current == null || current.savedToLibrary) return;

    final songsNotifier = ref.read(songsProvider.notifier);
    final playlistsNotifier = ref.read(playlistsProvider.notifier);
    final downloadsNotifier = ref.read(downloadsProvider.notifier);

    if (current.playlist != null) {
      final pl = current.playlist!;
      final plName = (pl.name?.trim().isNotEmpty == true)
          ? pl.name!.trim()
          : 'Playlist importada';
      final converted = <Song>[
        for (var i = 0; i < pl.tracks.length; i++)
          toSong(pl.tracks[i], album: plName, index: i),
      ];
      songsNotifier.addSongs(converted);
      playlistsNotifier.createWithSongs(
        plName,
        [for (final s in converted) s.id],
      );
      if (downloadMatched) {
        for (final s in converted) {
          if (s.videoId != null && s.videoId!.isNotEmpty) {
            downloadsNotifier.enqueue(s);
          }
        }
      }
    } else if (current.track != null) {
      final song = toSong(current.track!, album: 'Importadas', index: 0);
      songsNotifier.addSongs([song]);
      if (downloadMatched &&
          song.videoId != null &&
          song.videoId!.isNotEmpty) {
        downloadsNotifier.enqueue(song);
      }
    }

    state = AsyncData(current.copyWith(savedToLibrary: true));
  }

  void downloadSingleTrack(ImportedTrack track, {required String album}) {
    final song = toSong(track, album: album, index: 0);
    ref.read(songsProvider.notifier).addSongs([song]);
    ref.read(downloadsProvider.notifier).enqueue(song);
  }

  void reset() {
    state = const AsyncData(null);
  }

  static bool _isSingleTrackUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.startsWith('spotify:track:') || lower.contains('/track/')) {
      return true;
    }
    if ((lower.contains('youtube.com/watch') || lower.contains('youtu.be/')) &&
        !lower.contains('list=')) {
      return true;
    }
    return false;
  }

  static Song toSong(
    ImportedTrack t, {
    required String album,
    required int index,
  }) {
    final id = t.videoId?.isNotEmpty == true
        ? 'yt_${t.videoId}'
        : (t.id?.isNotEmpty == true
            ? 'sp_${t.id}'
            : 'imp_${DateTime.now().microsecondsSinceEpoch}_$index');
    return Song(
      id: id,
      title:
          (t.title?.trim().isNotEmpty == true) ? t.title!.trim() : 'Sem título',
      artist: (t.artist?.trim().isNotEmpty == true)
          ? t.artist!.trim()
          : 'Artista desconhecido',
      album: album,
      duration: Duration(seconds: t.duration ?? 0),
      downloaded: false,
      videoId: t.videoId,
      thumbnailUrl: t.thumbnailUrl,
    );
  }
}

final importControllerProvider =
    AsyncNotifierProvider<ImportController, ImportResultData?>(
  ImportController.new,
);

// ---- Settings ----
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _prefKey = 'sounddesk_theme_mode';

  @override
  ThemeMode build() {
    final raw = ref.watch(sharedPreferencesProvider)?.getString(_prefKey);
    return ThemeMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  void set(ThemeMode m) {
    state = m;
    ref.read(sharedPreferencesProvider)?.setString(_prefKey, m.name);
  }
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class BoolNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

/// Demo switch; replace with connectivity_plus.
final offlineProvider = NotifierProvider<BoolNotifier, bool>(BoolNotifier.new);

class QualityNotifier extends Notifier<String> {
  static const _prefKey = 'sounddesk_audio_quality';

  @override
  String build() =>
      ref.watch(sharedPreferencesProvider)?.getString(_prefKey) ?? 'Alta';

  void set(String v) {
    state = v;
    ref.read(sharedPreferencesProvider)?.setString(_prefKey, v);
  }
}

final audioQualityProvider =
    NotifierProvider<QualityNotifier, String>(QualityNotifier.new);

/// Whether the persistent mini player shows above the nav bar.
class MiniPlayerVisibilityNotifier extends Notifier<bool> {
  static const _prefKey = 'sounddesk_mini_player_visible';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider)?.getBool(_prefKey) ?? true;

  void set(bool v) {
    state = v;
    ref.read(sharedPreferencesProvider)?.setBool(_prefKey, v);
  }
}

final miniPlayerVisibleProvider =
    NotifierProvider<MiniPlayerVisibilityNotifier, bool>(
  MiniPlayerVisibilityNotifier.new,
);

/// Tracks whether the user completed first-launch setup (permissions + folder).
class SetupCompletedNotifier extends Notifier<bool> {
  static const _prefKey = 'sounddesk_setup_completed';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider)?.getBool(_prefKey) ?? false;

  void complete() {
    state = true;
    ref.read(sharedPreferencesProvider)?.setBool(_prefKey, true);
  }
}

final setupCompletedProvider =
    NotifierProvider<SetupCompletedNotifier, bool>(
  SetupCompletedNotifier.new,
);

/// Root folder where each playlist gets its own subfolder.
class StorageLocationNotifier extends Notifier<String> {
  static const _prefKey = 'sounddesk_storage_location';

  @override
  String build() =>
      ref.watch(sharedPreferencesProvider)?.getString(_prefKey) ??
      '/storage/emulated/0/SoundDesk';

  /// Returns null (accepted) or an error message.
  String? trySet(String path) {
    final p = path.trim();
    if (!p.startsWith('/')) return 'Informe um caminho absoluto.';
    if (p.length < 3) return 'Caminho muito curto.';
    state = p;
    ref.read(sharedPreferencesProvider)?.setString(_prefKey, p);
    return null;
  }

  /// Updates the root directory and migrates existing downloaded songs/covers.
  /// Returns the number of moved audio files, or null if path validation fails.
  Future<int> setAndMigrate(String path) async {
    final oldDir = state;
    final err = trySet(path);
    if (err != null) {
      throw FormatException(err);
    }
    final newDir = state;
    if (oldDir == newDir) return 0;

    final songs = ref.read(songsProvider).valueOrNull ?? const [];
    final updates = <String, ({String? localPath, String? coverPath})>{};
    var movedCount = 0;

    for (final song in songs) {
      final folder = AudioDownloadService.sanitizeFolderName(song.album);
      final targetDir = Directory('$newDir${Platform.pathSeparator}$folder');
      String? newLocalPath;
      String? newCoverPath;

      final oldAudio = song.localPath;
      if (oldAudio != null && oldAudio.isNotEmpty) {
        final src = File(oldAudio);
        if (await src.exists()) {
          if (!await targetDir.exists()) {
            await targetDir.create(recursive: true);
          }
          final fileName = src.uri.pathSegments.isNotEmpty
              ? src.uri.pathSegments.last
              : '${AudioDownloadService.sanitizeFileName('${song.artist} - ${song.title}')}.m4a';
          final dot = fileName.lastIndexOf('.');
          final base = dot > 0 ? fileName.substring(0, dot) : fileName;
          final ext = dot > 0 ? fileName.substring(dot + 1) : 'm4a';
          final unique = AudioDownloadService.uniqueFilename(
            baseName: base,
            ext: ext,
            directoryPath: targetDir.path,
          );
          final destPath = '${targetDir.path}${Platform.pathSeparator}$unique';
          try {
            await src.rename(destPath);
            newLocalPath = destPath;
            movedCount++;
          } on FileSystemException {
            try {
              await src.copy(destPath);
              await src.delete();
              newLocalPath = destPath;
              movedCount++;
            } catch (_) {}
          }
        }
      }

      final oldCover = song.coverPath;
      if (oldCover != null && oldCover.isNotEmpty) {
        final srcCover = File(oldCover);
        if (await srcCover.exists()) {
          final coversDir = Directory(
            '${targetDir.path}${Platform.pathSeparator}.covers',
          );
          if (!await coversDir.exists()) {
            await coversDir.create(recursive: true);
          }
          final coverName = srcCover.uri.pathSegments.isNotEmpty
              ? srcCover.uri.pathSegments.last
              : '${AudioDownloadService.sanitizeFileName('${song.artist} - ${song.title}')}.jpg';
          final destCover =
              '${coversDir.path}${Platform.pathSeparator}$coverName';
          try {
            await srcCover.rename(destCover);
            newCoverPath = destCover;
          } on FileSystemException {
            try {
              await srcCover.copy(destCover);
              await srcCover.delete();
              newCoverPath = destCover;
            } catch (_) {}
          }
        }
      }

      if (newLocalPath != null || newCoverPath != null) {
        updates[song.id] = (localPath: newLocalPath, coverPath: newCoverPath);
      }
    }

    if (updates.isNotEmpty) {
      ref.read(songsProvider.notifier).updateFilePaths(updates);
    }
    return movedCount;
  }
}

final storageLocationProvider =
    NotifierProvider<StorageLocationNotifier, String>(
  StorageLocationNotifier.new,
);
const storageSubfolders = [
  'Music',
  'Albums',
  'Playlists',
  'Covers',
  'Downloads',
];

// ---- Playlists ----
class PlaylistsNotifier extends Notifier<List<Playlist>> {
  @override
  List<Playlist> build() {
    final repo = ref.watch(libraryRepositoryProvider);
    if (repo is LocalLibraryRepository) {
      return repo.readPlaylistsSync();
    }
    repo.playlists().then((v) {
      if (v.isNotEmpty && state.isEmpty) {
        state = v;
      }
    });
    return const [];
  }

  void _persist(List<Playlist> lists) {
    unawaited(ref.read(libraryRepositoryProvider).savePlaylists(lists));
  }

  Playlist create(String name) => createWithSongs(name, const []);

  Playlist createWithSongs(String name, List<String> songIds) {
    final created = Playlist(
      id: 'p${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      songIds: songIds,
      updatedAt: DateTime.now(),
    );
    state = [created, ...state];
    _persist(state);
    return created;
  }

  void rename(String id, String name) {
    state = [
      for (final p in state) p.id == id ? p.copyWith(name: name) : p,
    ];
    _persist(state);
  }

  void customize(
    String id, {
    String? iconName,
    int? colorValue,
    String? coverPath,
    bool clearCoverPath = false,
  }) {
    state = [
      for (final p in state)
        if (p.id == id)
          p.copyWith(
            iconName: iconName,
            colorValue: colorValue,
            coverPath: coverPath,
            clearCoverPath: clearCoverPath,
          )
        else
          p,
    ];
    _persist(state);
  }

  void delete(String id) {
    state = state.where((p) => p.id != id).toList();
    _persist(state);
  }

  void addSong(String id, String songId) {
    state = [
      for (final p in state)
        if (p.id == id && !p.songIds.contains(songId))
          p.copyWith(songIds: [...p.songIds, songId])
        else
          p,
    ];
    _persist(state);
  }

  void removeSong(String playlistId, String songId) {
    state = [
      for (final p in state)
        if (p.id == playlistId)
          p.copyWith(
            songIds: p.songIds.where((id) => id != songId).toList(),
          )
        else
          p,
    ];
    _persist(state);
  }

  void removeSongFromAll(String songId) {
    final hasAny = state.any((p) => p.songIds.contains(songId));
    if (!hasAny) return;
    state = [
      for (final p in state)
        p.songIds.contains(songId)
            ? p.copyWith(
                songIds: p.songIds.where((id) => id != songId).toList(),
              )
            : p,
    ];
    _persist(state);
  }
}

final playlistsProvider =
    NotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

// ---- Downloads (native background downloader + notification + persistence) ----
class DownloadsNotifier extends Notifier<List<DownloadTask>> {
  final Set<String> _preparingIds = {};
  final Set<String> _canceledBeforeEnqueue = {};
  bool _bgReady = false;
  bool _disposed = false;
  Future<void>? _bgInitFuture;

  @override
  List<DownloadTask> build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final repo = ref.watch(libraryRepositoryProvider);
    unawaited(_ensureBackgroundReady());
    if (repo is LocalLibraryRepository) {
      return repo.readDownloadsSync();
    }
    repo.downloads().then((v) {
      if (v.isNotEmpty && state.isEmpty) {
        state = v;
      }
    });
    return const [];
  }

  Future<void> _ensureBackgroundReady() {
    return _bgInitFuture ??= _initBackground();
  }

  Future<void> _initBackground() async {
    try {
      final service = ref.read(audioDownloadServiceProvider);
      await service.initialize(
        onStatus: (update) => unawaited(_handleStatusUpdate(update)),
        onProgress: _handleProgressUpdate,
      );
      _bgReady = true;
      await _syncFromDatabase(service);
    } on MissingPluginException {
      _bgReady = false;
    } on UnimplementedError {
      _bgReady = false;
    } catch (_) {
      _bgReady = false;
    }
  }

  Future<void> _syncFromDatabase(AudioDownloadService service) async {
    try {
      final records = await service.getTrackedRecords();
      final byId = {for (final r in records) r.taskId: r};
      var changed = false;

      for (final task in state) {
        final rec = byId[task.id];
        if (rec == null) {
          if (task.status == DownloadStatus.downloading) {
            _updateTask(
              task.id,
              (t) => t.copyWith(
                status: DownloadStatus.failed,
                errorMessage: 'Download interrompido.',
              ),
              persist: false,
            );
            changed = true;
          }
          continue;
        }

        if (rec.status == bg.TaskStatus.complete &&
            task.status != DownloadStatus.completed) {
          String? path;
          try {
            path = await rec.task.filePath();
          } catch (_) {}
          final total =
              rec.expectedFileSize > 0 ? rec.expectedFileSize : task.total;
          _updateTask(
            task.id,
            (t) => t.copyWith(
              status: DownloadStatus.completed,
              received: total > 0 ? total : t.received,
              total: total,
              localPath: path,
            ),
            persist: false,
          );
          ref
              .read(songsProvider.notifier)
              .markDownloaded(task.song.id, localPath: path);
          changed = true;
        } else if (rec.status == bg.TaskStatus.running &&
            task.status != DownloadStatus.downloading) {
          _updateTask(
            task.id,
            (t) => t.copyWith(status: DownloadStatus.downloading),
            persist: false,
          );
          changed = true;
        } else if ((rec.status == bg.TaskStatus.failed ||
                rec.status == bg.TaskStatus.notFound) &&
            task.status != DownloadStatus.failed) {
          _updateTask(
            task.id,
            (t) => t.copyWith(
              status: DownloadStatus.failed,
              errorMessage: rec.exception?.description ?? 'Falha no download.',
            ),
            persist: false,
          );
          changed = true;
        }
      }

      if (changed) _persist();
    } catch (_) {}
  }

  void _persist() {
    unawaited(ref.read(libraryRepositoryProvider).saveDownloads(state));
  }

  void enqueue(Song s) {
    if (s.downloaded) return;
    final existingIdx = state.indexWhere((t) => t.song.id == s.id);
    if (existingIdx >= 0) {
      if (state[existingIdx].status == DownloadStatus.failed) {
        retry(state[existingIdx].id);
      }
      return;
    }
    final task = DownloadTask(
      id: 'd${s.id}',
      song: s,
      status: DownloadStatus.queued,
    );
    state = [...state, task];
    _persist();
    unawaited(_enqueueNative(task));
  }

  Future<void> _enqueueNative(DownloadTask task) async {
    if (_preparingIds.contains(task.id)) return;
    _preparingIds.add(task.id);
    _canceledBeforeEnqueue.remove(task.id);

    try {
      await _ensureBackgroundReady();
      if (_canceledBeforeEnqueue.remove(task.id) ||
          !state.any((t) => t.id == task.id)) {
        return;
      }

      final service = ref.read(audioDownloadServiceProvider);
      final baseDir = ref.read(storageLocationProvider);
      final prepared = await service.enqueueBackgroundDownload(
        task.song,
        baseStorageDir: baseDir,
      );

      if (_canceledBeforeEnqueue.remove(task.id) ||
          !state.any((t) => t.id == task.id)) {
        if (_bgReady) {
          await service.cancelBackgroundDownload(task.id);
        }
        return;
      }

      if (prepared.expectedBytes > 0 || prepared.coverPath != null) {
        _updateTask(
          task.id,
          (t) => t.copyWith(
            total: prepared.expectedBytes > 0
                ? prepared.expectedBytes
                : t.total,
            coverPath: prepared.coverPath,
          ),
        );
      }
    } on ApiException catch (e) {
      _updateTask(
        task.id,
        (t) => t.copyWith(
          status: DownloadStatus.failed,
          errorMessage: e.message,
        ),
      );
    } catch (e) {
      _updateTask(
        task.id,
        (t) => t.copyWith(
          status: DownloadStatus.failed,
          errorMessage: e.toString(),
        ),
      );
    } finally {
      _preparingIds.remove(task.id);
    }
  }

  Future<void> _handleStatusUpdate(bg.TaskStatusUpdate update) async {
    if (_disposed) return;
    final taskId = update.task.taskId;
    final idx = state.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;

    final meta = _decodeMeta(update.task.metaData);
    final songId = (meta['songId'] as String?) ?? state[idx].song.id;
    final metaBytes = (meta['expectedBytes'] as num?)?.toInt() ?? 0;

    switch (update.status) {
      case bg.TaskStatus.enqueued:
      case bg.TaskStatus.waitingToRetry:
      case bg.TaskStatus.paused:
        _updateTask(
          taskId,
          (t) => t.copyWith(status: DownloadStatus.queued),
        );
      case bg.TaskStatus.running:
        _updateTask(
          taskId,
          (t) => t.copyWith(
            status: DownloadStatus.downloading,
            total: t.total > 0 ? t.total : metaBytes,
            errorMessage: '',
          ),
        );
      case bg.TaskStatus.complete:
        final coverPath = (meta['coverPath'] as String?) ?? state[idx].coverPath;
        _updateTask(
          taskId,
          (t) {
            final finalTotal = t.total > 0 ? t.total : metaBytes;
            return t.copyWith(
              status: DownloadStatus.completed,
              received: finalTotal > 0 ? finalTotal : t.received,
              total: finalTotal,
              coverPath: coverPath,
            );
          },
        );
        ref
            .read(songsProvider.notifier)
            .markDownloaded(songId, coverPath: coverPath);
        try {
          final savedPath = await update.task.filePath();
          if (_disposed) return;
          if (savedPath.isNotEmpty) {
            _updateTask(
              taskId,
              (t) => t.copyWith(localPath: savedPath),
            );
            ref
                .read(songsProvider.notifier)
                .markDownloaded(songId, localPath: savedPath, coverPath: coverPath);
          }
        } catch (_) {}
      case bg.TaskStatus.failed:
      case bg.TaskStatus.notFound:
        final err = update.exception?.description ??
            (update.status == bg.TaskStatus.notFound
                ? 'Stream expirado ou não encontrado (404).'
                : 'Falha no download.');
        _updateTask(
          taskId,
          (t) => t.copyWith(
            status: DownloadStatus.failed,
            errorMessage: err,
          ),
        );
      case bg.TaskStatus.canceled:
        state = state.where((t) => t.id != taskId).toList();
        _persist();
    }
  }

  void _handleProgressUpdate(bg.TaskProgressUpdate update) {
    if (update.progress < 0) return;
    final taskId = update.task.taskId;
    final idx = state.indexWhere((t) => t.id == taskId);
    if (idx < 0) return;

    final meta = _decodeMeta(update.task.metaData);
    final metaBytes = (meta['expectedBytes'] as num?)?.toInt() ?? 0;
    final current = state[idx];
    final effectiveTotal = update.hasExpectedFileSize
        ? update.expectedFileSize
        : (current.total > 0 ? current.total : metaBytes);
    final received =
        effectiveTotal > 0 ? (update.progress * effectiveTotal).round() : 0;

    _updateTask(
      taskId,
      (t) => t.copyWith(
        status: DownloadStatus.downloading,
        received: received,
        total: effectiveTotal,
      ),
      persist: false,
    );
  }

  static Map<String, dynamic> _decodeMeta(String raw) {
    if (raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  void _updateTask(
    String id,
    DownloadTask Function(DownloadTask) fn, {
    bool persist = true,
  }) {
    if (_disposed) return;
    state = [
      for (final t in state)
        if (t.id == id) fn(t) else t,
    ];
    if (persist) _persist();
  }

  void retry(String id) {
    final idx = state.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    _updateTask(
      id,
      (t) => t.copyWith(
        status: DownloadStatus.queued,
        received: 0,
        errorMessage: '',
      ),
    );
    unawaited(_enqueueNative(state[idx]));
  }

  void remove(String id) {
    _canceledBeforeEnqueue.add(id);
    if (_bgReady) {
      unawaited(
        ref.read(audioDownloadServiceProvider).cancelBackgroundDownload(id),
      );
    }
    state = state.where((t) => t.id != id).toList();
    _persist();
  }

  void clearFinished() {
    state = state
        .where((t) =>
            t.status != DownloadStatus.completed &&
            t.status != DownloadStatus.failed)
        .toList();
    _persist();
  }
}

final downloadsProvider =
    NotifierProvider<DownloadsNotifier, List<DownloadTask>>(
  DownloadsNotifier.new,
);

// ---- Player ----
class PlayerState {
  final Song? song;
  final List<Song> queue;
  final bool playing;
  final Duration position;
  final double volume;
  const PlayerState({
    this.song,
    this.queue = const [],
    this.playing = false,
    this.position = Duration.zero,
    this.volume = 0.8,
  });
  PlayerState copyWith({
    Song? song,
    List<Song>? queue,
    bool? playing,
    Duration? position,
    double? volume,
  }) =>
      PlayerState(
        song: song ?? this.song,
        queue: queue ?? this.queue,
        playing: playing ?? this.playing,
        position: position ?? this.position,
        volume: volume ?? this.volume,
      );
}

class PlayerNotifier extends Notifier<PlayerState> {
  ja.AudioPlayer? _audioPlayer;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<ja.PlayerState>? _stateSub;
  Timer? _fallbackTimer;
  bool _usingNativeAudio = false;
  bool _disposed = false;

  @override
  PlayerState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _fallbackTimer?.cancel();
      _posSub?.cancel();
      _stateSub?.cancel();
      _audioPlayer?.dispose();
    });
    return const PlayerState();
  }

  ja.AudioPlayer? _ensurePlayer() {
    if (_audioPlayer != null) return _audioPlayer;
    try {
      final player = ja.AudioPlayer();
      _audioPlayer = player;
      _posSub = player.positionStream.listen((pos) {
        if (!_disposed && _usingNativeAudio) {
          state = state.copyWith(position: pos);
        }
      });
      _stateSub = player.playerStateStream.listen((ps) {
        if (_disposed || !_usingNativeAudio) return;
        if (ps.processingState == ja.ProcessingState.completed) {
          skip(1);
        } else {
          state = state.copyWith(playing: ps.playing);
        }
      });
      return player;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  void play(Song s, List<Song> queue) {
    _fallbackTimer?.cancel();
    state = PlayerState(
      song: s,
      queue: queue,
      playing: true,
      position: Duration.zero,
      volume: state.volume,
    );
    unawaited(_loadAndPlay(s));
  }

  Future<void> _loadAndPlay(Song s) async {
    final path = s.localPath;
    if (path != null && path.isNotEmpty && File(path).existsSync()) {
      final player = _ensurePlayer();
      if (player != null) {
        try {
          _usingNativeAudio = true;
          await player.setVolume(state.volume);
          await player.setFilePath(path);
          if (_disposed || state.song?.id != s.id) return;
          await player.play();
          return;
        } on MissingPluginException {
          _usingNativeAudio = false;
        } catch (_) {
          _usingNativeAudio = false;
        }
      }
    }

    _usingNativeAudio = false;
    _startFallbackClock();
  }

  void _startFallbackClock() {
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final s = state.song;
      if (s == null || _disposed) return;
      final next = state.position + const Duration(seconds: 1);
      if (s.duration > Duration.zero && next >= s.duration) {
        skip(1);
      } else {
        state = state.copyWith(position: next);
      }
    });
  }

  void toggle() {
    if (state.song == null) return;
    if (_usingNativeAudio && _audioPlayer != null) {
      if (state.playing) {
        unawaited(_audioPlayer!.pause());
      } else {
        unawaited(_audioPlayer!.play());
      }
      state = state.copyWith(playing: !state.playing);
      return;
    }

    if (state.playing) {
      _fallbackTimer?.cancel();
    } else {
      _startFallbackClock();
    }
    state = state.copyWith(playing: !state.playing);
  }

  void skip(int dir) {
    final s = state.song;
    if (s == null || state.queue.isEmpty) return;
    if (dir < 0 && state.position.inSeconds > 3) return seek(Duration.zero);
    final i = state.queue.indexWhere((e) => e.id == s.id);
    final currentIndex = i < 0 ? 0 : i;
    final nextIndex = (currentIndex + dir) % state.queue.length;
    final nextSong = state.queue[nextIndex];
    play(nextSong, state.queue);
  }

  void stop() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    if (_usingNativeAudio && _audioPlayer != null) {
      unawaited(_audioPlayer!.stop());
    }
    state = state.copyWith(playing: false);
  }

  void close() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _usingNativeAudio = false;
    if (_audioPlayer != null) {
      unawaited(_audioPlayer!.stop());
    }
    state = const PlayerState();
  }

  void seek(Duration d) {
    if (_usingNativeAudio && _audioPlayer != null) {
      unawaited(_audioPlayer!.seek(d));
    }
    state = state.copyWith(position: d);
  }

  void setVolume(double v) {
    if (_audioPlayer != null) {
      unawaited(_audioPlayer!.setVolume(v));
    }
    state = state.copyWith(volume: v);
  }
}

final playerProvider =
    NotifierProvider<PlayerNotifier, PlayerState>(PlayerNotifier.new);
