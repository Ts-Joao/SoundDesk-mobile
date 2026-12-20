import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

// ---- Infra & API ----
class ApiBaseUrlNotifier extends Notifier<String> {
  @override
  String build() => ApiConfig.baseUrl;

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
    return null;
  }
}

final apiBaseUrlProvider =
    NotifierProvider<ApiBaseUrlNotifier, String>(ApiBaseUrlNotifier.new);

final apiClientProvider = Provider<ApiClient>((_) => ApiClient());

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

final audioDownloadServiceProvider = Provider<AudioDownloadService>(
  (ref) => AudioDownloadService(
    client: ref.watch(apiClientProvider),
    metadataRepo: ref.watch(metadataRepositoryProvider),
    matchingRepo: ref.watch(matchingRepositoryProvider),
  ),
);

final libraryRepositoryProvider = Provider<LibraryRepository>((_) => MockLibraryRepository());

class SongsNotifier extends AsyncNotifier<List<Song>> {
  @override
  Future<List<Song>> build() => ref.watch(libraryRepositoryProvider).songs();

  void addSongs(List<Song> newSongs) {
    final current = state.valueOrNull ?? const [];
    final existingIds = {for (final s in current) s.id};
    final toAdd = [
      for (final s in newSongs)
        if (!existingIds.contains(s.id)) s,
    ];
    if (toAdd.isEmpty) return;
    state = AsyncData([...toAdd, ...current]);
  }

  void markDownloaded(String songId, {String? localPath}) {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData([
      for (final s in current)
        if (s.id == songId) s.copyWith(downloaded: true, localPath: localPath) else s,
    ]);
  }
}

final songsProvider = AsyncNotifierProvider<SongsNotifier, List<Song>>(SongsNotifier.new);

/// Derived, cached by Riverpod: only recomputes when the song list actually
/// changes, so Library/Albums tab switches don't re-scan the catalog.
final albumsProvider = Provider<List<AlbumInfo>>((ref) {
  final songs = ref.watch(songsProvider).valueOrNull ?? const [];
  final byAlbum = <String, List<Song>>{};
  for (final s in songs) {
    byAlbum.putIfAbsent(s.album, () => []).add(s);
  }
  return [for (final e in byAlbum.entries) AlbumInfo(name: e.key, artist: e.value.first.artist, songs: e.value)];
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
  const AlbumInfo({required this.name, required this.artist, required this.songs});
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
      final plName = (pl.name?.trim().isNotEmpty == true) ? pl.name!.trim() : 'Playlist importada';
      final converted = <Song>[];
      for (var i = 0; i < pl.tracks.length; i++) {
        converted.add(_toSong(pl.tracks[i], album: plName, index: i));
      }
      songsNotifier.addSongs(converted);
      playlistsNotifier.createWithSongs(plName, [for (final s in converted) s.id]);
      if (downloadMatched) {
        for (final s in converted) {
          if (s.videoId != null && s.videoId!.isNotEmpty) {
            downloadsNotifier.enqueue(s);
          }
        }
      }
    } else if (current.track != null) {
      final song = _toSong(current.track!, album: 'Importadas', index: 0);
      songsNotifier.addSongs([song]);
      if (downloadMatched && song.videoId != null && song.videoId!.isNotEmpty) {
        downloadsNotifier.enqueue(song);
      }
    }

    state = AsyncData(current.copyWith(savedToLibrary: true));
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

  static Song _toSong(ImportedTrack t, {required String album, required int index}) {
    final id = t.videoId?.isNotEmpty == true
        ? 'yt_${t.videoId}'
        : (t.id?.isNotEmpty == true
            ? 'sp_${t.id}'
            : 'imp_${DateTime.now().microsecondsSinceEpoch}_$index');
    return Song(
      id: id,
      title: (t.title?.trim().isNotEmpty == true) ? t.title!.trim() : 'Sem título',
      artist: (t.artist?.trim().isNotEmpty == true) ? t.artist!.trim() : 'Artista desconhecido',
      album: album,
      duration: Duration(seconds: t.duration ?? 0),
      downloaded: false,
      videoId: t.videoId,
      thumbnailUrl: t.thumbnailUrl,
    );
  }
}

final importControllerProvider =
    AsyncNotifierProvider<ImportController, ImportResultData?>(ImportController.new);

// ---- Settings ----
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system; // persist with SQLite/shared_prefs later
  void set(ThemeMode m) => state = m;
}
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class BoolNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}
/// Demo switch; replace with connectivity_plus.
final offlineProvider = NotifierProvider<BoolNotifier, bool>(BoolNotifier.new);

class QualityNotifier extends Notifier<String> {
  @override
  String build() => 'Alta';
  void set(String v) => state = v;
}
final audioQualityProvider = NotifierProvider<QualityNotifier, String>(QualityNotifier.new);

/// Whether the persistent mini player shows above the nav bar.
/// Settings → Player → "Mostrar mini player".
class MiniPlayerVisibilityNotifier extends Notifier<bool> {
  @override
  bool build() => true; // persist with SharedPreferences later
  void set(bool v) => state = v;
}
final miniPlayerVisibleProvider = NotifierProvider<MiniPlayerVisibilityNotifier, bool>(MiniPlayerVisibilityNotifier.new);

/// Root folder for SoundDesk/{Music,Albums,Playlists,Covers,Downloads}.
/// Backed today by a plain string; swap for path_provider + file_picker
/// (Android SAF / iOS document picker) without touching the UI.
class StorageLocationNotifier extends Notifier<String> {
  @override
  String build() => '/storage/emulated/0/SoundDesk';

  /// Returns null (accepted) or an error message.
  String? trySet(String path) {
    final p = path.trim();
    if (!p.startsWith('/')) return 'Informe um caminho absoluto.';
    if (p.length < 3) return 'Caminho muito curto.';
    state = p;
    return null;
  }
}
final storageLocationProvider = NotifierProvider<StorageLocationNotifier, String>(StorageLocationNotifier.new);
const storageSubfolders = ['Music', 'Albums', 'Playlists', 'Covers', 'Downloads'];

// ---- Playlists ----
class PlaylistsNotifier extends Notifier<List<Playlist>> {
  @override
  List<Playlist> build() {
    ref.read(libraryRepositoryProvider).playlists().then((v) => state = v);
    return const [];
  }

  void create(String name) => createWithSongs(name, const []);

  void createWithSongs(String name, List<String> songIds) => state = [
        Playlist(
          id: 'p${DateTime.now().microsecondsSinceEpoch}',
          name: name,
          songIds: songIds,
          updatedAt: DateTime.now(),
        ),
        ...state,
      ];

  void rename(String id, String name) => state = [for (final p in state) p.id == id ? p.copyWith(name: name) : p];
  void delete(String id) => state = state.where((p) => p.id != id).toList();
  void addSong(String id, String songId) => state = [
        for (final p in state)
          if (p.id == id && !p.songIds.contains(songId)) p.copyWith(songIds: [...p.songIds, songId]) else p
      ];
}
final playlistsProvider = NotifierProvider<PlaylistsNotifier, List<Playlist>>(PlaylistsNotifier.new);

// ---- Downloads (real API/Dio download + mock fallback) ----
class DownloadsNotifier extends Notifier<List<DownloadTask>> {
  Timer? _timer;
  final Map<String, CancelToken> _cancelTokens = {};

  @override
  List<DownloadTask> build() {
    ref.onDispose(() {
      _timer?.cancel();
      for (final token in _cancelTokens.values) {
        token.cancel();
      }
      _cancelTokens.clear();
    });
    ref.read(libraryRepositoryProvider).downloads().then((v) {
      state = v;
      _ensureTimer();
    });
    return const [];
  }

  bool _isMockTask(DownloadTask t) =>
      t.song.videoId == null && RegExp(r'^s\d+$').hasMatch(t.song.id);

  void _ensureTimer() {
    if (!state.any((t) => _isMockTask(t) && (t.status == DownloadStatus.downloading || t.status == DownloadStatus.queued))) {
      return;
    }
    _timer ??= Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  void _tick() {
    var list = [...state];
    if (!list.any((t) => _isMockTask(t) && t.status == DownloadStatus.downloading)) {
      final i = list.indexWhere((t) => _isMockTask(t) && t.status == DownloadStatus.queued);
      if (i >= 0) list[i] = list[i].copyWith(status: DownloadStatus.downloading);
    }
    list = [
      for (final t in list)
        if (_isMockTask(t) && t.status == DownloadStatus.downloading)
          (t.received + 180000 >= t.total)
              ? t.copyWith(status: DownloadStatus.completed, received: t.total)
              : t.copyWith(received: t.received + 180000)
        else
          t
    ];
    state = list;
    if (!list.any((t) => _isMockTask(t) && (t.status == DownloadStatus.downloading || t.status == DownloadStatus.queued))) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void enqueue(Song s) {
    if (state.any((t) => t.song.id == s.id)) return;
    final taskId = 'd${s.id}';
    final isMock = s.videoId == null && RegExp(r'^s\d+$').hasMatch(s.id);
    state = [
      ...state,
      DownloadTask(
        id: taskId,
        song: s,
        status: DownloadStatus.queued,
        total: isMock ? 5500000 : 0,
      ),
    ];
    if (isMock) {
      _ensureTimer();
    } else {
      _processRealQueue();
    }
  }

  void _processRealQueue() {
    if (state.any((t) => !_isMockTask(t) && t.status == DownloadStatus.downloading)) {
      return;
    }
    final nextIndex = state.indexWhere((t) => !_isMockTask(t) && t.status == DownloadStatus.queued);
    if (nextIndex < 0) return;

    final task = state[nextIndex];
    unawaited(_runRealDownload(task));
  }

  Future<void> _runRealDownload(DownloadTask task) async {
    final token = CancelToken();
    _cancelTokens[task.id] = token;
    _updateTask(task.id, (t) => t.copyWith(status: DownloadStatus.downloading, received: 0, errorMessage: ''));

    try {
      final service = ref.read(audioDownloadServiceProvider);
      final baseDir = ref.read(storageLocationProvider);
      final savedPath = await service.downloadSong(
        task.song,
        baseStorageDir: baseDir,
        cancelToken: token,
        onProgress: (received, total) {
          _updateTask(
            task.id,
            (t) => t.copyWith(
              received: received,
              total: total > 0 ? total : t.total,
            ),
          );
        },
      );

      _updateTask(
        task.id,
        (t) => t.copyWith(
          status: DownloadStatus.completed,
          received: t.total > 0 ? t.total : t.received,
          localPath: savedPath,
        ),
      );
      ref.read(songsProvider.notifier).markDownloaded(task.song.id, localPath: savedPath);
    } on ApiException catch (e) {
      if (e.code != 'CANCELLED') {
        _updateTask(
          task.id,
          (t) => t.copyWith(status: DownloadStatus.failed, errorMessage: e.message),
        );
      }
    } catch (e) {
      _updateTask(
        task.id,
        (t) => t.copyWith(status: DownloadStatus.failed, errorMessage: e.toString()),
      );
    } finally {
      _cancelTokens.remove(task.id);
      _processRealQueue();
    }
  }

  void _updateTask(String id, DownloadTask Function(DownloadTask) fn) {
    state = [for (final t in state) if (t.id == id) fn(t) else t];
  }

  void retry(String id) {
    final idx = state.indexWhere((t) => t.id == id);
    if (idx < 0) return;
    final task = state[idx];
    _updateTask(id, (t) => t.copyWith(status: DownloadStatus.queued, received: 0, errorMessage: ''));
    if (_isMockTask(task)) {
      _ensureTimer();
    } else {
      _processRealQueue();
    }
  }

  void remove(String id) {
    _cancelTokens.remove(id)?.cancel();
    state = state.where((t) => t.id != id).toList();
    if (!state.any((t) => _isMockTask(t) && (t.status == DownloadStatus.downloading || t.status == DownloadStatus.queued))) {
      _timer?.cancel();
      _timer = null;
    }
    _processRealQueue();
  }
}
final downloadsProvider = NotifierProvider<DownloadsNotifier, List<DownloadTask>>(DownloadsNotifier.new);

// ---- Album zip download ----
enum AlbumZipPhase { idle, preparing, zipping, done, error }

class AlbumZipState {
  final AlbumZipPhase phase;
  final int done, total;
  const AlbumZipState({this.phase = AlbumZipPhase.idle, this.done = 0, this.total = 0});
  AlbumZipState copyWith({AlbumZipPhase? phase, int? done}) =>
      AlbumZipState(phase: phase ?? this.phase, done: done ?? this.done, total: total);
}

/// One notifier instance per album (keyed by album name) via .family, so
/// progress for one album never rebuilds another album's screen.
class AlbumZipNotifier extends FamilyNotifier<AlbumZipState, String> {
  Timer? _timer;
  @override
  AlbumZipState build(String arg) {
    ref.onDispose(() => _timer?.cancel());
    return const AlbumZipState();
  }

  void start(int songCount) {
    _timer?.cancel();
    state = AlbumZipState(phase: AlbumZipPhase.preparing, done: 0, total: songCount);
    var i = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 450), (t) {
      i++;
      if (i <= songCount) {
        state = state.copyWith(phase: AlbumZipPhase.preparing, done: i);
      } else if (i == songCount + 1) {
        state = state.copyWith(phase: AlbumZipPhase.zipping);
      } else {
        state = state.copyWith(phase: AlbumZipPhase.done);
        t.cancel(); // TODO: write real zip via `archive` pkg into storageLocationProvider path
      }
    });
  }

  void reset() { _timer?.cancel(); state = const AlbumZipState(); }
}
final albumZipProvider = NotifierProvider.family<AlbumZipNotifier, AlbumZipState, String>(AlbumZipNotifier.new);

// ---- Player (fake clock; swap for just_audio) ----
class PlayerState {
  final Song? song;
  final List<Song> queue;
  final bool playing;
  final Duration position;
  final double volume;
  const PlayerState({this.song, this.queue = const [], this.playing = false, this.position = Duration.zero, this.volume = 0.8});
  PlayerState copyWith({Song? song, List<Song>? queue, bool? playing, Duration? position, double? volume}) => PlayerState(
      song: song ?? this.song, queue: queue ?? this.queue, playing: playing ?? this.playing,
      position: position ?? this.position, volume: volume ?? this.volume);
}

class PlayerNotifier extends Notifier<PlayerState> {
  Timer? _timer;
  @override
  PlayerState build() {
    ref.onDispose(() => _timer?.cancel());
    return const PlayerState();
  }

  void play(Song s, List<Song> queue) {
    state = PlayerState(song: s, queue: queue, playing: true, volume: state.volume);
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final s = state.song;
      if (s == null) return;
      final next = state.position + const Duration(seconds: 1);
      next >= s.duration ? skip(1) : state = state.copyWith(position: next);
    });
  }

  void toggle() {
    if (state.song == null) return;
    if (state.playing) {
      _timer?.cancel();
    } else {
      _start();
    }
    state = state.copyWith(playing: !state.playing);
  }

  void skip(int dir) {
    final s = state.song;
    if (s == null || state.queue.isEmpty) return;
    if (dir < 0 && state.position.inSeconds > 3) return seek(Duration.zero);
    final i = state.queue.indexWhere((e) => e.id == s.id);
    final n = state.queue[(i + dir) % state.queue.length];
    state = state.copyWith(song: n, position: Duration.zero);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    state = state.copyWith(playing: false);
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    state = const PlayerState();
  }

  void seek(Duration d) => state = state.copyWith(position: d);
  void setVolume(double v) => state = state.copyWith(volume: v);
}
final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(PlayerNotifier.new);
