import '../../core/network/api_client.dart';
import '../models/api_models.dart';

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