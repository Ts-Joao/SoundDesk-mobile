import 'dart:convert';
import 'dart:typed_data';

import 'package:background_downloader/background_downloader.dart' as bg;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sounddesk_mobile/core/config/api_config.dart';
import 'package:sounddesk_mobile/core/network/api_client.dart';
import 'package:sounddesk_mobile/core/network/api_exception.dart';
import 'package:sounddesk_mobile/core/theme/app_theme.dart';
import 'package:sounddesk_mobile/features/import/import_screen.dart';
import 'package:sounddesk_mobile/features/search/search_screen.dart';
import 'package:sounddesk_mobile/shared/data/import_repository.dart';
import 'package:sounddesk_mobile/shared/data/library_repository.dart';
import 'package:sounddesk_mobile/shared/data/matching_repository.dart';
import 'package:sounddesk_mobile/shared/data/metadata_repository.dart';
import 'package:sounddesk_mobile/shared/data/search_repository.dart';
import 'package:sounddesk_mobile/shared/models/models.dart';
import 'package:sounddesk_mobile/shared/providers.dart';
import 'package:sounddesk_mobile/shared/services/audio_download_service.dart';

typedef AdapterHandler = Future<ResponseBody> Function(RequestOptions options);

class _FakeHttpAdapter implements HttpClientAdapter {
  final AdapterHandler handler;
  _FakeHttpAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> data, int status) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

ApiClient _makeFakeClient(AdapterHandler handler) {
  final dio = Dio(BaseOptions(baseUrl: 'http://test.local/api'));
  dio.httpClientAdapter = _FakeHttpAdapter(handler);
  return ApiClient(dio: dio);
}

class _EmptyLibraryRepo extends LibraryRepository {
  @override
  Future<List<Song>> songs() async => const [];

  @override
  Future<List<Playlist>> playlists() async => const [];

  @override
  Future<List<DownloadTask>> downloads() async => const [];
}

class _FakeBackgroundDownloaderClient implements BackgroundDownloaderClient {
  bg.TaskStatusCallback? onStatus;
  bg.TaskProgressCallback? onProgress;
  final List<bg.DownloadTask> enqueued = [];
  final List<String> canceled = [];
  bool permissionRequested = false;

  @override
  Future<void> initialize({
    required String group,
    required bg.TaskStatusCallback onStatus,
    required bg.TaskProgressCallback onProgress,
  }) async {
    this.onStatus = onStatus;
    this.onProgress = onProgress;
  }

  @override
  Future<List<bg.TaskRecord>> allRecords(String group) async => const [];

  @override
  Future<void> ensureNotificationPermission() async {
    permissionRequested = true;
  }

  @override
  Future<bool> enqueue(bg.DownloadTask task) async {
    enqueued.add(task);
    return true;
  }

  @override
  Future<bool> cancel(String taskId) async {
    canceled.add(taskId);
    return true;
  }
}

void main() {
  test('ApiConfig.normalize strips trailing slash', () {
    expect(ApiConfig.normalize('http://localhost:8000/api/'),
        'http://localhost:8000/api');
    expect(ApiConfig.normalize('  http://10.0.2.2:8000/api '),
        'http://10.0.2.2:8000/api');
  });

  test('ApiClient maps FastAPI error envelope to ApiException', () async {
    final client = _makeFakeClient((_) async => _jsonBody({
          'success': false,
          'error': {
            'code': 'RATE_LIMIT_EXCEEDED',
            'message': 'Muitas requisições.',
          },
        }, 429));

    await expectLater(
      client.get('/search', queryParameters: {'q': 'test'}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'RATE_LIMIT_EXCEEDED')
            .having((e) => e.statusCode, 'statusCode', 429)
            .having((e) => e.message, 'message', 'Muitas requisições.'),
      ),
    );
  });

  test('Import, Search, Metadata and Matching repositories parse API responses',
      () async {
    final client = _makeFakeClient((options) async {
      if (options.path == '/imports/playlist') {
        return _jsonBody({
          'name': 'Funk',
          'total_tracks': 1,
          'matched_tracks': 1,
          'tracks': [
            {
              'id': 'sp1',
              'title': 'Só Pra Você',
              'artist': 'DJ AK7',
              'duration': 139,
              'video_id': 'yt123',
              'youtube_url': 'https://www.youtube.com/watch?v=yt123',
              'matched': true,
              'match_score': 0.85,
            }
          ],
        }, 201);
      }
      if (options.path == '/search') {
        return _jsonBody({
          'query': 'numb',
          'limit': 10,
          'total': 1,
          'results': [
            {
              'video_id': 'kXYiU_JCYtU',
              'title': 'Numb',
              'artist': 'Linkin Park',
              'duration': 186,
              'source_url': 'https://www.youtube.com/watch?v=kXYiU_JCYtU',
            }
          ],
        }, 200);
      }
      if (options.path == '/metadata/youtube/kXYiU_JCYtU') {
        return _jsonBody({
          'video_id': 'kXYiU_JCYtU',
          'title': 'Numb',
          'artist': 'Linkin Park',
          'duration': 186,
          'source_url': 'https://www.youtube.com/watch?v=kXYiU_JCYtU',
          'format': {
            'stream_url': 'https://cdn.example.com/numb.m4a',
            'ext': 'm4a',
            'acodec': 'mp4a.40.2',
            'abr': 128.0,
            'filesize': 3000000,
            'http_headers': {'User-Agent': 'yt-dlp'},
          },
        }, 200);
      }
      if (options.path == '/matching') {
        return _jsonBody({
          'matched': true,
          'query': 'Linkin Park - Numb',
          'video_id': 'kXYiU_JCYtU',
          'youtube_url': 'https://www.youtube.com/watch?v=kXYiU_JCYtU',
          'score': 0.92,
          'candidates': [],
        }, 200);
      }
      return _jsonBody({}, 404);
    });

    final playlist = await ImportRepository(client)
        .importPlaylist('https://open.spotify.com/playlist/4mc13TpUkoPhQ2OtOUKdBl');
    expect(playlist.name, 'Funk');
    expect(playlist.matchedTracks, 1);
    expect(playlist.tracks.first.videoId, 'yt123');

    final search = await SearchRepository(client).search('numb');
    expect(search.length, 1);
    expect(search.first.videoId, 'kXYiU_JCYtU');

    final meta = await MetadataRepository(client).getYoutubeMetadata('kXYiU_JCYtU');
    expect(meta.format?.ext, 'm4a');
    expect(meta.format?.streamUrl, 'https://cdn.example.com/numb.m4a');

    final match = await MatchingRepository(client).matchTrack(
      title: 'Numb',
      artist: 'Linkin Park',
    );
    expect(match.matched, isTrue);
    expect(match.videoId, 'kXYiU_JCYtU');
  });

  testWidgets('ImportScreen imports playlist from API and displays tracks',
      (WidgetTester tester) async {
    final client = _makeFakeClient((options) async {
      if (options.path == '/imports/playlist') {
        return _jsonBody({
          'name': 'Rock Mix',
          'total_tracks': 1,
          'matched_tracks': 1,
          'tracks': [
            {
              'id': 't1',
              'title': 'Everlong',
              'artist': 'Foo Fighters',
              'duration': 250,
              'video_id': 'yt_everlong',
              'youtube_url': 'https://www.youtube.com/watch?v=yt_everlong',
              'matched': true,
              'match_score': 0.95,
            }
          ],
        }, 201);
      }
      return _jsonBody({}, 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_EmptyLibraryRepo()),
          apiClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const ImportScreen(),
        ),
      ),
    );

    await tester.enterText(
      find.byType(TextField),
      'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
    );
    await tester.pump();
    await tester.tap(find.text('Importar'));
    await tester.pumpAndSettle();

    expect(find.text('Rock Mix'), findsOneWidget);
    expect(find.text('1 de 1 músicas encontradas no YouTube'), findsOneWidget);
    expect(find.text('Everlong'), findsOneWidget);
  });

  testWidgets('SearchScreen displays online YouTube results from API',
      (WidgetTester tester) async {
    final client = _makeFakeClient((options) async {
      if (options.path == '/search') {
        return _jsonBody({
          'query': 'everlong',
          'limit': 10,
          'total': 1,
          'results': [
            {
              'video_id': 'eBG7P-K-r1Y',
              'title': 'Foo Fighters - Everlong',
              'artist': 'Foo Fighters',
              'duration': 250,
              'source_url': 'https://www.youtube.com/watch?v=eBG7P-K-r1Y',
            }
          ],
        }, 200);
      }
      return _jsonBody({}, 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_EmptyLibraryRepo()),
          apiClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: const SearchScreen(),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'everlong');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(find.text('Resultados online (YouTube)'), findsOneWidget);
    expect(find.text('Foo Fighters - Everlong'), findsOneWidget);
  });

  test('Playlists and songs persist across ProviderContainer restarts', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container1 = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    await container1.read(songsProvider.future);
    final created = container1.read(playlistsProvider.notifier).create('Treino');
    container1.read(songsProvider.notifier).addSongs(const [
      Song(
        id: 'yt_1',
        title: 'Musica 1',
        artist: 'Artista',
        album: 'Treino',
        duration: Duration(seconds: 180),
        downloaded: false,
        videoId: 'yt_1',
      ),
    ]);
    container1.read(playlistsProvider.notifier).addSong(created.id, 'yt_1');
    container1.read(playlistsProvider.notifier).rename(created.id, 'Treino Pesado');
    // Let unawaited SharedPreferences writes complete.
    await Future<void>.delayed(Duration.zero);
    container1.dispose();

    final container2 = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container2.dispose);
    final restoredSongs = await container2.read(songsProvider.future);
    final restoredPlaylists = container2.read(playlistsProvider);

    expect(restoredSongs.length, 1);
    expect(restoredSongs.first.title, 'Musica 1');
    expect(restoredPlaylists.length, 1);
    expect(restoredPlaylists.first.name, 'Treino Pesado');
    expect(restoredPlaylists.first.songIds, ['yt_1']);

    container2.read(playlistsProvider.notifier).delete(created.id);
    await Future<void>.delayed(Duration.zero);
    expect(container2.read(playlistsProvider), isEmpty);
  });

  test('DownloadsNotifier enqueues native background task and tracks progress',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fakeBg = _FakeBackgroundDownloaderClient();
    final client = _makeFakeClient((options) async {
      if (options.path == '/metadata/youtube/vid_bg') {
        return _jsonBody({
          'video_id': 'vid_bg',
          'title': 'Song BG',
          'artist': 'Artist BG',
          'duration': 200,
          'source_url': 'https://www.youtube.com/watch?v=vid_bg',
          'format': {
            'stream_url': 'https://cdn.example.com/bg.m4a',
            'ext': 'm4a',
            'filesize': 4000000,
            'http_headers': {'User-Agent': 'yt-dlp'},
          },
        }, 200);
      }
      return _jsonBody({}, 404);
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(client),
        backgroundDownloaderClientProvider.overrideWithValue(fakeBg),
      ],
    );
    addTearDown(container.dispose);

    const song = Song(
      id: 'yt_vid_bg',
      title: 'Song BG',
      artist: 'Artist BG',
      album: 'Album BG',
      duration: Duration(seconds: 200),
      downloaded: false,
      videoId: 'vid_bg',
    );
    await container.read(songsProvider.future);
    container.read(songsProvider.notifier).addSongs([song]);

    container.read(downloadsProvider.notifier).enqueue(song);
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(fakeBg.permissionRequested, isTrue);
    expect(fakeBg.enqueued.length, 1);
    final bgTask = fakeBg.enqueued.first;
    expect(bgTask.taskId, 'dyt_vid_bg');
    expect(bgTask.url, 'https://cdn.example.com/bg.m4a');
    expect(bgTask.group, AudioDownloadService.downloadGroup);
    expect(bgTask.displayName, 'Artist BG - Song BG');

    fakeBg.onStatus?.call(bg.TaskStatusUpdate(bgTask, bg.TaskStatus.running));
    fakeBg.onProgress?.call(bg.TaskProgressUpdate(bgTask, 0.5, 4000000));
    var current = container.read(downloadsProvider).first;
    expect(current.status, DownloadStatus.downloading);
    expect(current.received, 2000000);
    expect(current.total, 4000000);

    fakeBg.onStatus?.call(bg.TaskStatusUpdate(bgTask, bg.TaskStatus.complete));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    current = container.read(downloadsProvider).first;
    expect(current.status, DownloadStatus.completed);
    final updatedSongs = container.read(songsProvider).requireValue;
    expect(updatedSongs.first.downloaded, isTrue);
  });
}
