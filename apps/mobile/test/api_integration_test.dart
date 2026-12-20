import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

class _EmptyLibraryRepo implements LibraryRepository {
  @override
  Future<List<Song>> songs() async => const [];

  @override
  Future<List<Playlist>> playlists() async => const [];

  @override
  Future<List<DownloadTask>> downloads() async => const [];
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
}
