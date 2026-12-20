import '../../core/network/api_client.dart';
import '../models/api_models.dart';

class MatchingRepository {
  final ApiClient _client;

  const MatchingRepository(this._client);

  Future<MatchResult> matchTrack({
    required String title,
    String? artist,
    int? duration,
  }) async {
    final json = await _client.post(
      '/matching',
      data: {
        'title': title,
        if (artist != null && artist.trim().isNotEmpty) 'artist': artist.trim(),
        if (duration != null && duration >= 0) 'duration': duration,
      },
    );
    return MatchResult.fromJson(json);
  }
}
