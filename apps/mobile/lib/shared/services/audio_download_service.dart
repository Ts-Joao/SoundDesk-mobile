import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bg;
import 'package:path_provider/path_provider.dart';

import '../../core/network/api_exception.dart';
import '../data/matching_repository.dart';
import '../data/metadata_repository.dart';
import '../models/models.dart';

class PreparedDownload {
  final String taskId;
  final String songId;
  final String streamUrl;
  final Map<String, String> headers;
  final String filename;
  final String directory;
  final bg.BaseDirectory baseDirectory;
  final String displayName;
  final int expectedBytes;
  final String? thumbnailUrl;
  final String? coverPath;

  const PreparedDownload({
    required this.taskId,
    required this.songId,
    required this.streamUrl,
    required this.headers,
    required this.filename,
    required this.directory,
    required this.baseDirectory,
    required this.displayName,
    required this.expectedBytes,
    this.thumbnailUrl,
    this.coverPath,
  });
}

abstract class BackgroundDownloaderClient {
  Future<void> initialize({
    required String group,
    required bg.TaskStatusCallback onStatus,
    required bg.TaskProgressCallback onProgress,
  });

  Future<List<bg.TaskRecord>> allRecords(String group);

  Future<void> ensureNotificationPermission();

  Future<bool> enqueue(bg.DownloadTask task);

  Future<bool> cancel(String taskId);
}

class NativeBackgroundDownloaderClient implements BackgroundDownloaderClient {
  bool _initialized = false;

  @override
  Future<void> initialize({
    required String group,
    required bg.TaskStatusCallback onStatus,
    required bg.TaskProgressCallback onProgress,
  }) async {
    if (_initialized) return;
    _initialized = true;

    final downloader = bg.FileDownloader();
    await downloader.configure(
      globalConfig: [
        (bg.Config.holdingQueue, (2, 2, null)),
      ],
      androidConfig: [
        (bg.Config.runInForeground, bg.Config.always),
      ],
    );

    downloader.configureNotificationForGroup(
      group,
      running: const bg.TaskNotification(
        'Baixando {displayName}',
        '{progress} · {networkSpeed} · {timeRemaining}',
      ),
      complete: const bg.TaskNotification(
        'Download concluído',
        '{displayName}',
      ),
      error: const bg.TaskNotification(
        'Erro ao baixar',
        '{displayName}',
      ),
      paused: const bg.TaskNotification(
        'Download pausado',
        '{displayName}',
      ),
      canceled: const bg.TaskNotification(
        'Download cancelado',
        '{displayName}',
      ),
      progressBar: true,
    );

    downloader.registerCallbacks(
      group: group,
      taskStatusCallback: onStatus,
      taskProgressCallback: onProgress,
    );

    await downloader.trackTasksInGroup(group);
    await downloader.resumeFromBackground();
  }

  @override
  Future<List<bg.TaskRecord>> allRecords(String group) =>
      bg.FileDownloader().database.allRecords(group: group);

  @override
  Future<void> ensureNotificationPermission() async {
    final permissions = bg.FileDownloader().permissions;
    final status = await permissions.status(bg.PermissionType.notifications);
    if (status != bg.PermissionStatus.granted) {
      await permissions.request(bg.PermissionType.notifications);
    }
  }

  @override
  Future<bool> enqueue(bg.DownloadTask task) =>
      bg.FileDownloader().enqueue(task);

  @override
  Future<bool> cancel(String taskId) =>
      bg.FileDownloader().cancelTaskWithId(taskId);
}

class AudioDownloadService {
  static const downloadGroup = 'sounddesk_audio';

  final MetadataRepository _metadataRepo;
  final MatchingRepository _matchingRepo;
  final BackgroundDownloaderClient _bgClient;

  AudioDownloadService({
    required MetadataRepository metadataRepo,
    required MatchingRepository matchingRepo,
    BackgroundDownloaderClient? bgClient,
  })  : _metadataRepo = metadataRepo,
        _matchingRepo = matchingRepo,
        _bgClient = bgClient ?? NativeBackgroundDownloaderClient();

  Future<void> initialize({
    required bg.TaskStatusCallback onStatus,
    required bg.TaskProgressCallback onProgress,
  }) =>
      _bgClient.initialize(
        group: downloadGroup,
        onStatus: onStatus,
        onProgress: onProgress,
      );

  Future<List<bg.TaskRecord>> getTrackedRecords() =>
      _bgClient.allRecords(downloadGroup);

  Future<PreparedDownload> prepareDownload(
    Song song, {
    required String baseStorageDir,
  }) async {
    var videoId = song.videoId;
    if (videoId == null || videoId.isEmpty) {
      final match = await _matchingRepo.matchTrack(
        title: song.title,
        artist: song.artist,
        duration:
            song.duration.inSeconds > 0 ? song.duration.inSeconds : null,
      );
      if (!match.matched || match.videoId == null || match.videoId!.isEmpty) {
        throw const ApiException(
          code: 'NO_MATCH',
          message: 'Nenhuma correspondência encontrada no YouTube.',
        );
      }
      videoId = match.videoId;
    }

    final metadata = await _metadataRepo.getYoutubeMetadata(
      videoId!,
      includeFormat: true,
    );
    final format = metadata.format;
    if (format == null || format.streamUrl.isEmpty) {
      throw const ApiException(
        code: 'NO_AUDIO_FORMAT',
        message: 'Nenhum stream de áudio disponível para esta música.',
      );
    }

    final rawExt =
        (format.ext ?? 'm4a').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final ext = rawExt.isEmpty ? 'm4a' : rawExt;
    final folderName = sanitizeFolderName(song.album);
    final baseFileName = sanitizeFileName('${song.artist} - ${song.title}');
    final filename = uniqueFilename(
      baseName: baseFileName,
      ext: ext,
      directoryPath: _resolveAbsoluteDirPath(baseStorageDir, folderName),
    );
    final (baseDir, directory) = resolvePlaylistDestination(
      baseStorageDir,
      folderName,
    );
    // Prefer the track's own cover returned by yt-dlp metadata.
    final thumbUrl = (metadata.thumbnailUrl?.isNotEmpty == true)
        ? metadata.thumbnailUrl
        : song.thumbnailUrl;
    final savedCoverPath = await _downloadCoverIfPossible(
      thumbUrl,
      baseStorageDir: baseStorageDir,
      folderName: folderName,
      baseFileName: baseFileName,
    );

    return PreparedDownload(
      taskId: 'd${song.id}',
      songId: song.id,
      streamUrl: format.streamUrl,
      headers: format.httpHeaders,
      filename: filename,
      directory: directory,
      baseDirectory: baseDir,
      displayName: '${song.artist} - ${song.title}',
      expectedBytes: format.filesize ?? 0,
      thumbnailUrl: thumbUrl,
      coverPath: savedCoverPath,
    );
  }

  Future<String?> _downloadCoverIfPossible(
    String? url, {
    required String baseStorageDir,
    required String folderName,
    required String baseFileName,
  }) async {
    if (url == null || url.trim().isEmpty) return null;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }

    try {
      final coversDir = await _resolveCoversDir(baseStorageDir, folderName);
      final target = File(
        '${coversDir.path}${Platform.pathSeparator}$baseFileName.jpg',
      );
      if (await target.exists() && await target.length() > 0) {
        return target.path;
      }

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.getUrl(uri);
        final res = await req.close();
        if (res.statusCode != 200) return null;
        final sink = target.openWrite();
        await res.pipe(sink);
        return target.path;
      } finally {
        client.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _resolveCoversDir(
    String baseStorageDir,
    String folderName,
  ) async {
    final trimmed = baseStorageDir.trim();
    if (trimmed.isNotEmpty && trimmed != '/storage/emulated/0/SoundDesk') {
      final custom = Directory(
        '$trimmed${Platform.pathSeparator}$folderName${Platform.pathSeparator}.covers',
      );
      try {
        if (!await custom.exists()) {
          await custom.create(recursive: true);
        }
        return custom;
      } catch (_) {}
    }
    final appDocs = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${appDocs.path}${Platform.pathSeparator}SoundDesk${Platform.pathSeparator}$folderName${Platform.pathSeparator}.covers',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<PreparedDownload> enqueueBackgroundDownload(
    Song song, {
    required String baseStorageDir,
  }) async {
    await _bgClient.ensureNotificationPermission();
    final prepared = await prepareDownload(
      song,
      baseStorageDir: baseStorageDir,
    );

    final bgTask = bg.DownloadTask(
      taskId: prepared.taskId,
      url: prepared.streamUrl,
      headers: prepared.headers,
      filename: prepared.filename,
      directory: prepared.directory,
      baseDirectory: prepared.baseDirectory,
      group: downloadGroup,
      updates: bg.Updates.statusAndProgress,
      retries: 2,
      allowPause: true,
      displayName: prepared.displayName,
      metaData: jsonEncode({
        'songId': prepared.songId,
        'expectedBytes': prepared.expectedBytes,
        if (prepared.coverPath != null) 'coverPath': prepared.coverPath,
      }),
    );

    final ok = await _bgClient.enqueue(bgTask);
    if (!ok) {
      throw const ApiException(
        code: 'ENQUEUE_FAILED',
        message: 'Não foi possível agendar o download em segundo plano.',
      );
    }
    return prepared;
  }

  Future<bool> cancelBackgroundDownload(String taskId) =>
      _bgClient.cancel(taskId);

  static Future<String> resolvePlaylistDirPath(
    String baseStorageDir,
    String playlistName,
  ) async {
    final folder = sanitizeFolderName(playlistName);
    final trimmed = baseStorageDir.trim();
    if (trimmed.isNotEmpty && trimmed != '/storage/emulated/0/SoundDesk') {
      return '$trimmed${Platform.pathSeparator}$folder';
    }
    try {
      final appDocs = await getApplicationDocumentsDirectory();
      return '${appDocs.path}${Platform.pathSeparator}SoundDesk${Platform.pathSeparator}$folder';
    } catch (_) {
      return '${Directory.systemTemp.path}${Platform.pathSeparator}SoundDesk${Platform.pathSeparator}$folder';
    }
  }

  static String? _resolveAbsoluteDirPath(
    String baseStorageDir,
    String folderName,
  ) {
    final trimmed = baseStorageDir.trim();
    if (trimmed.isNotEmpty && trimmed != '/storage/emulated/0/SoundDesk') {
      return '$trimmed${Platform.pathSeparator}$folderName';
    }
    return null;
  }

  static (bg.BaseDirectory, String) resolvePlaylistDestination(
    String baseStorageDir,
    String folderName,
  ) {
    final trimmed = baseStorageDir.trim();
    if (trimmed.isNotEmpty && trimmed != '/storage/emulated/0/SoundDesk') {
      return (
        bg.BaseDirectory.root,
        '$trimmed${Platform.pathSeparator}$folderName',
      );
    }
    return (
      bg.BaseDirectory.applicationDocuments,
      'SoundDesk/$folderName',
    );
  }

  static String uniqueFilename({
    required String baseName,
    required String ext,
    required String? directoryPath,
  }) {
    final candidate = '$baseName.$ext';
    if (directoryPath == null || directoryPath.isEmpty) return candidate;
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) return candidate;
    if (!File('${dir.path}${Platform.pathSeparator}$candidate').existsSync()) {
      return candidate;
    }
    for (var i = 2; i < 1000; i++) {
      final numbered = '$baseName ($i).$ext';
      if (!File('${dir.path}${Platform.pathSeparator}$numbered').existsSync()) {
        return numbered;
      }
    }
    return '${baseName}_${DateTime.now().millisecondsSinceEpoch}.$ext';
  }

  static String sanitizeFolderName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    return cleaned.isEmpty ? 'Playlist' : cleaned;
  }

  static String sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    return cleaned.isEmpty ? 'audio' : cleaned;
  }
}
