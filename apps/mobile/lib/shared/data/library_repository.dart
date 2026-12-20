import '../models/models.dart';

/// Contract for local library persistence (SQLite/filesystem).
abstract class LibraryRepository {
  Future<List<Song>> songs();
  Future<List<Playlist>> playlists();
  Future<List<DownloadTask>> downloads();
}

/// Default empty local library (no mock/fake data).
class LocalLibraryRepository implements LibraryRepository {
  @override
  Future<List<Song>> songs() async => const [];

  @override
  Future<List<Playlist>> playlists() async => const [];

  @override
  Future<List<DownloadTask>> downloads() async => const [];
}
