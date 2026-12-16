import '../../core/network/api_client.dart';
import '../models/api_models.dart';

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