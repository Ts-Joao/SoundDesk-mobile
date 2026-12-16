import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../models/api_models.dart';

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