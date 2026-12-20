import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../data/matching_repository.dart';
import '../data/metadata_repository.dart';
import '../models/models.dart';

class AudioDownloadService {
  final ApiClient _client;
  final MetadataRepository _metadataRepo;
  final MatchingRepository _matchingRepo;

  const AudioDownloadService({
    required ApiClient client,
    required MetadataRepository metadataRepo,
    required MatchingRepository matchingRepo,
  })  : _client = client,
        _metadataRepo = metadataRepo,
        _matchingRepo = matchingRepo;

  Future<String> downloadSong(
    Song song, {
    required String baseStorageDir,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    var videoId = song.videoId;
    if (videoId == null || videoId.isEmpty) {
      final match = await _matchingRepo.matchTrack(
        title: song.title,
        artist: song.artist,
        duration: song.duration.inSeconds > 0 ? song.duration.inSeconds : null,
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

    final targetDir = await _resolveWritableDownloadsDir(baseStorageDir);
    final ext = (format.ext ?? 'm4a').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final fileName = _sanitizeFileName('${song.artist} - ${song.title}.$ext');
    final filePath = '${targetDir.path}${Platform.pathSeparator}$fileName';

    final expectedBytes = format.filesize ?? 0;
    if (expectedBytes > 0) {
      onProgress?.call(0, expectedBytes);
    }

    await _client.downloadFile(
      format.streamUrl,
      filePath,
      headers: format.httpHeaders,
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        final effectiveTotal = total > 0 ? total : expectedBytes;
        onProgress?.call(received, effectiveTotal);
      },
    );

    return filePath;
  }

  Future<Directory> _resolveWritableDownloadsDir(String baseStorageDir) async {
    final primary = Directory(
      '$baseStorageDir${Platform.pathSeparator}Downloads',
    );
    try {
      if (!await primary.exists()) {
        await primary.create(recursive: true);
      }
      return primary;
    } on FileSystemException {
      final fallback = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}SoundDesk${Platform.pathSeparator}Downloads',
      );
      if (!await fallback.exists()) {
        await fallback.create(recursive: true);
      }
      return fallback;
    }
  }

  static String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]+'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return cleaned.isEmpty ? 'audio.m4a' : cleaned;
  }
}
