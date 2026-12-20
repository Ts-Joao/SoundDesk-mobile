# Guia: Criando o `ApiClient` no Flutter (SoundDesk Mobile)

Este guia ensina passo a passo como implementar a camada de comunicação HTTP do **SoundDesk Mobile** para consumir a **SoundDesk Mobile API** (`apps/api`), mantendo a arquitetura prevista no projeto:

```text
UI (Screens / Widgets)
   ↓
Controllers / Notifiers (Riverpod: loading / error / success)
   ↓
Repositories (Import, Search, Metadata, Matching)
   ↓
ApiClient (HTTP, baseUrl, timeouts, tratamento de erros)
   ↓
FastAPI (http://<host>:8000/api)
```

---

## 1. Dependência HTTP no `pubspec.yaml`

No `apps/mobile/pubspec.yaml`, você já usa `flutter_riverpod` e `go_router`. Adicione o pacote **`dio`** (recomendado por ter `BaseOptions`, `interceptors`, timeouts nativos e cancelamento com `CancelToken`) ou **`http`**.

Este guia usa **`dio`** (se preferir `http`, a estrutura dos métodos é equivalente):

```yaml
dependencies:
  flutter:
    sdk: flutter
  flutter_riverpod: ^2.5.1
  go_router: ^14.2.0
  google_fonts: ^6.2.1
  collection: ^1.18.0
  dio: ^5.7.0
```

Depois rode:

```bash
cd apps/mobile
flutter pub get
```

---

## 2. Estrutura de Pastas Recomendada

Dentro de `apps/mobile/lib/`:

```text
lib/
├── core/
│   ├── config/
│   │   └── api_config.dart          # URL base por ambiente (--dart-define)
│   └── network/
│       ├── api_client.dart          # Cliente HTTP central (Dio + interceptors)
│       └── api_exception.dart       # Exceção padronizada da API
├── shared/
│   ├── models/
│   │   └── api_models.dart          # DTOs das respostas da FastAPI
│   └── data/
│       ├── import_repository.dart   # POST /imports/playlist e /imports/track
│       ├── search_repository.dart   # GET /search
│       ├── metadata_repository.dart # GET /metadata/youtube/{video_id}
│       └── matching_repository.dart # POST /matching
```

---

## 3. Configuração da URL da API (`api_config.dart`)

No emulador Android, `localhost` aponta para o próprio celular virtual — o host da sua máquina é **`10.0.2.2`**. No simulador iOS ou Linux desktop, é **`localhost`**. Em dispositivo físico ou produção, passe via `--dart-define`.

Crie `lib/core/config/api_config.dart`:

```dart
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;

class ApiConfig {
  ApiConfig._();

  static const String _envUrl = String.fromEnvironment('API_BASE_URL');

  static String get baseUrl {
    if (_envUrl.isNotEmpty) return _envUrl;

    if (kIsWeb) return 'http://localhost:8000/api';
    if (Platform.isAndroid) return 'http://10.0.2.2:8000/api';
    return 'http://localhost:8000/api';
  }

  static const Duration connectTimeout = Duration(seconds: 10);
  // Importar playlists grandes com matching via yt-dlp pode levar alguns segundos.
  static const Duration receiveTimeout = Duration(seconds: 60);
}
```

> **Dica para rodar em celular físico ou produção:**
> ```bash
> flutter run --dart-define=API_BASE_URL=http://192.168.1.50:8000/api
> ```

---

## 4. Padronização de Erros (`api_exception.dart`)

A API retorna erros sempre no formato:

```json
{
  "success": false,
  "error": {
    "code": "RATE_LIMIT_EXCEEDED",
    "message": "Muitas requisições. Tente novamente em instantes."
  }
}
```

Crie `lib/core/network/api_exception.dart` para traduzir erros de rede, timeout e respostas HTTP da API para uma exceção única:

```dart
import 'package:dio/dio.dart';

class ApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;

  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  factory ApiException.fromDioException(DioException error) {
    final statusCode = error.response?.statusCode;
    final data = error.response?.data;

    if (data is Map<String, dynamic> && data['error'] is Map<String, dynamic>) {
      final err = data['error'] as Map<String, dynamic>;
      return ApiException(
        code: (err['code'] as String?) ?? 'API_ERROR',
        message: (err['message'] as String?) ?? 'Erro ao comunicar com a API.',
        statusCode: statusCode,
      );
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return ApiException(
          code: 'TIMEOUT',
          message: 'Tempo limite excedido ao conectar com o servidor.',
          statusCode: statusCode,
        );
      case DioExceptionType.connectionError:
        return ApiException(
          code: 'CONNECTION_ERROR',
          message: 'Não foi possível conectar ao servidor. Verifique sua internet.',
          statusCode: statusCode,
        );
      case DioExceptionType.cancel:
        return const ApiException(
          code: 'CANCELLED',
          message: 'Requisição cancelada.',
        );
      default:
        return ApiException(
          code: 'NETWORK_ERROR',
          message: error.message ?? 'Erro inesperado de rede.',
          statusCode: statusCode,
        );
    }
  }

  @override
  String toString() => 'ApiException($code, status=$statusCode): $message';
}
```

---

## 5. Implementando o `ApiClient` (`api_client.dart`)

Crie `lib/core/network/api_client.dart`. Ele encapsula o `Dio`, configura headers padrão, logging em debug e conversão automática de erros para `ApiException`:

```dart
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;

import '../config/api_config.dart';
import 'api_exception.dart';

class ApiClient {
  late final Dio _dio;

  ApiClient({Dio? dio}) {
    _dio = dio ??
        Dio(
          BaseOptions(
            baseUrl: ApiConfig.baseUrl,
            connectTimeout: ApiConfig.connectTimeout,
            receiveTimeout: ApiConfig.receiveTimeout,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        );

    if (kDebugMode) {
      _dio.interceptors.add(
        LogInterceptor(
          requestBody: true,
          responseBody: false,
          logPrint: (obj) => debugPrint(obj.toString()),
        ),
      );
    }
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return response.data ?? <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        path,
        data: data,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return response.data ?? <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
```

---

## 6. Modelos de Resposta (`api_models.dart`)

Espelhe os schemas da FastAPI (`TrackSchema`, `PlaylistSchema`, `SearchResponse`, `YoutubeMetadataResponse`, `MatchResult`) em `lib/shared/models/api_models.dart`:

```dart
class ImportedTrack {
  final String? id;
  final String? title;
  final String? artist;
  final int? duration;
  final String? thumbnailUrl;
  final String? source;
  final String? sourceUrl;
  final String? originalUrl;
  final String? youtubeUrl;
  final String? videoId;
  final bool matched;
  final double? matchScore;
  final String? searchQuery;

  const ImportedTrack({
    this.id,
    this.title,
    this.artist,
    this.duration,
    this.thumbnailUrl,
    this.source,
    this.sourceUrl,
    this.originalUrl,
    this.youtubeUrl,
    this.videoId,
    this.matched = true,
    this.matchScore,
    this.searchQuery,
  });

  factory ImportedTrack.fromJson(Map<String, dynamic> json) => ImportedTrack(
        id: json['id'] as String?,
        title: json['title'] as String?,
        artist: json['artist'] as String?,
        duration: (json['duration'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnail_url'] as String?,
        source: json['source'] as String?,
        sourceUrl: json['source_url'] as String?,
        originalUrl: json['original_url'] as String?,
        youtubeUrl: json['youtube_url'] as String?,
        videoId: json['video_id'] as String?,
        matched: (json['matched'] as bool?) ?? true,
        matchScore: (json['match_score'] as num?)?.toDouble(),
        searchQuery: json['search_query'] as String?,
      );
}

class ImportedPlaylist {
  final String? name;
  final String? description;
  final String? coverUrl;
  final String? source;
  final String? sourceUrl;
  final int totalTracks;
  final int matchedTracks;
  final List<ImportedTrack> tracks;

  const ImportedPlaylist({
    this.name,
    this.description,
    this.coverUrl,
    this.source,
    this.sourceUrl,
    required this.totalTracks,
    required this.matchedTracks,
    required this.tracks,
  });

  factory ImportedPlaylist.fromJson(Map<String, dynamic> json) =>
      ImportedPlaylist(
        name: json['name'] as String?,
        description: json['description'] as String?,
        coverUrl: json['cover_url'] as String?,
        source: json['source'] as String?,
        sourceUrl: json['source_url'] as String?,
        totalTracks: (json['total_tracks'] as num?)?.toInt() ?? 0,
        matchedTracks: (json['matched_tracks'] as num?)?.toInt() ?? 0,
        tracks: (json['tracks'] as List<dynamic>? ?? const [])
            .map((e) => ImportedTrack.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class SearchTrackItem {
  final String videoId;
  final String title;
  final String? artist;
  final int? duration;
  final String? thumbnailUrl;
  final String sourceUrl;

  const SearchTrackItem({
    required this.videoId,
    required this.title,
    this.artist,
    this.duration,
    this.thumbnailUrl,
    required this.sourceUrl,
  });

  factory SearchTrackItem.fromJson(Map<String, dynamic> json) =>
      SearchTrackItem(
        videoId: json['video_id'] as String,
        title: json['title'] as String,
        artist: json['artist'] as String?,
        duration: (json['duration'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnail_url'] as String?,
        sourceUrl: json['source_url'] as String,
      );
}

class AudioFormatInfo {
  final String streamUrl;
  final String? ext;
  final String? acodec;
  final double? abr;
  final int? filesize;
  final Map<String, String> httpHeaders;

  const AudioFormatInfo({
    required this.streamUrl,
    this.ext,
    this.acodec,
    this.abr,
    this.filesize,
    this.httpHeaders = const {},
  });

  factory AudioFormatInfo.fromJson(Map<String, dynamic> json) =>
      AudioFormatInfo(
        streamUrl: json['stream_url'] as String,
        ext: json['ext'] as String?,
        acodec: json['acodec'] as String?,
        abr: (json['abr'] as num?)?.toDouble(),
        filesize: (json['filesize'] as num?)?.toInt(),
        httpHeaders: (json['http_headers'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, v.toString())),
      );
}

class YoutubeMetadata {
  final String videoId;
  final String? title;
  final String? artist;
  final int? duration;
  final String? thumbnailUrl;
  final String sourceUrl;
  final AudioFormatInfo? format;

  const YoutubeMetadata({
    required this.videoId,
    this.title,
    this.artist,
    this.duration,
    this.thumbnailUrl,
    required this.sourceUrl,
    this.format,
  });

  factory YoutubeMetadata.fromJson(Map<String, dynamic> json) =>
      YoutubeMetadata(
        videoId: json['video_id'] as String,
        title: json['title'] as String?,
        artist: json['artist'] as String?,
        duration: (json['duration'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnail_url'] as String?,
        sourceUrl: json['source_url'] as String,
        format: json['format'] is Map<String, dynamic>
            ? AudioFormatInfo.fromJson(json['format'] as Map<String, dynamic>)
            : null,
      );
}
```

---

## 7. Repositories (Consumindo o `ApiClient`)

Crie um repository por domínio para manter a UI desacoplada de HTTP:

### `lib/shared/data/import_repository.dart`

```dart
import '../../core/network/api_client.dart';
import '../models/api_models.dart.dart';

class ImportRepository {
  final ApiClient _client;

  const ImportRepository(this._client);

  Future<ImportedPlaylist> importPlaylist(String url) async {
    final json = await _client.post('/imports/playlist', data: {'url': url});
    return ImportedPlaylist.fromJson(json);
  }

  Future<ImportedTrack> importTrack(String url) async {
    final json = await _client.post('/imports/track', data: {'url': url});
    return ImportedTrack.fromJson(json);
  }
}
```

### `lib/shared/data/search_repository.dart`

```dart
import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../models/api_models.dart.dart';

class SearchRepository {
  final ApiClient _client;

  const SearchRepository(this._client);

  Future<List<SearchTrackItem>> search(
    String query, {
    int limit = 10,
    CancelToken? cancelToken,
  }) async {
    final json = await _client.get(
      '/search',
      queryParameters: {'q': query, 'limit': limit},
      cancelToken: cancelToken,
    );
    final raw = json['results'] as List<dynamic>? ?? const [];
    return raw
        .map((e) => SearchTrackItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
```

### `lib/shared/data/metadata_repository.dart`

```dart
import '../../core/network/api_client.dart';
import '../models/api_models.dart.dart';

class MetadataRepository {
  final ApiClient _client;

  const MetadataRepository(this._client);

  Future<YoutubeMetadata> getYoutubeMetadata(
    String videoId, {
    bool includeFormat = true,
  }) async {
    final json = await _client.get(
      '/metadata/youtube/$videoId',
      queryParameters: {'include_format': includeFormat},
    );
    return YoutubeMetadata.fromJson(json);
  }
}
```

---

## 8. Ligando no Riverpod (`providers.dart` + Controller)

No `apps/mobile/lib/shared/providers.dart`, registre o `ApiClient` e os repositories como `Provider`:

```dart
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
```

Exemplo de **Controller** com estados de **loading / error / success** usando `AsyncNotifier`:

```dart
class ImportPlaylistController extends AsyncNotifier<ImportedPlaylist?> {
  @override
  ImportedPlaylist? build() => null;

  Future<void> importUrl(String url) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(importRepositoryProvider).importPlaylist(url),
    );
  }
}

final importPlaylistControllerProvider =
    AsyncNotifierProvider<ImportPlaylistController, ImportedPlaylist?>(
  ImportPlaylistController.new,
);
```

E na UI (`ImportScreen`):

```dart
final importState = ref.watch(importPlaylistControllerProvider);

importState.when(
  data: (playlist) {
    if (playlist == null) return const Text('Cole uma URL do Spotify ou YouTube');
    return Text('${playlist.name} (${playlist.matchedTracks}/${playlist.totalTracks} músicas)');
  },
  loading: () => const CircularProgressIndicator(),
  error: (err, _) {
    final msg = err is ApiException ? err.message : err.toString();
    return Text('Erro: $msg');
  },
);
```

---

## 9. Fluxo Completo até o Download no Dispositivo

1. O usuário cola a URL da playlist ou faixa do Spotify na `ImportScreen`.
2. `ImportController` chama `ImportRepository.importPlaylist(url)` (`POST /api/imports/playlist`) ou `importTrack(url)` (`POST /api/imports/track`).
3. A API extrai as faixas via Spotify Embed e retorna cada música já com `video_id` e `youtube_url` encontrados via `yt-dlp`.
4. Ao tocar em **"Salvar e baixar"**, o `ImportController` cria a playlist local, adiciona as músicas em `songsProvider` e enfileira os itens em `downloadsProvider`.
5. `DownloadsNotifier` delega para `AudioDownloadService.downloadSong(...)`:
   - Se a faixa ainda não tiver `videoId`, chama `MatchingRepository.matchTrack(...)` (`POST /api/matching`).
   - Chama `MetadataRepository.getYoutubeMetadata(videoId)` (`GET /api/metadata/youtube/{video_id}`).
   - Usa `ApiClient.downloadFile(format.streamUrl, filePath, headers: format.httpHeaders)` para salvar o arquivo localmente na pasta `Downloads` com progresso real em bytes.

---

## 10. Passo a Passo para Comunicar o App Mobile com a API

### Cenário A — Emulador Android (mesma máquina)
1. Suba a API:
   ```bash
   docker compose up -d --build
   ```
2. Confirme que a API responde no host:
   ```bash
   curl http://localhost:8000/api/health
   ```
3. Rode o Flutter no emulador (o `ApiConfig` já usa `http://10.0.2.2:8000/api` automaticamente no Android):
   ```bash
   cd apps/mobile
   flutter run
   ```

### Cenário B — Celular Físico na Mesma Rede Wi-Fi
1. Descubra o IP local do seu computador:
   ```bash
   hostname -I
   ```
2. Garanta que a porta `8000` esteja liberada no firewall (Fedora/firewalld):
   ```bash
   sudo firewall-cmd --add-port=8000/tcp
   ```
3. Rode ou gere o APK passando o IP da máquina via `--dart-define`:
   ```bash
   cd apps/mobile
   flutter run --dart-define=API_BASE_URL=http://192.168.1.50:8000/api
   # ou para gerar o APK:
   flutter build apk --release --dart-define=API_BASE_URL=http://192.168.1.50:8000/api
   ```
4. No próprio app, você também pode abrir **Configurações → Servidor (API)**, editar o endereço e clicar em **"Testar conexão"** (`GET /api/health`) sem precisar recompilar o APK.

### Cenário C — Produção (HTTPS)
1. Suba a API com `docker-compose.prod.yaml` atrás de um proxy reverso HTTPS (Nginx/Caddy/Traefik/Cloudflare) com domínio próprio, definindo `CORS_ORIGINS` e `DOCS_ENABLED=false` em `apps/api/.env`.
2. Gere o build apontando para o domínio HTTPS:
   ```bash
   flutter build apk --release --dart-define=API_BASE_URL=https://api.seudominio.com/api
   ```
