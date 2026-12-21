class Song {
  final String id, title, artist, album;
  final Duration duration;
  final bool downloaded;
  final String? videoId;
  final String? thumbnailUrl;
  final String? localPath;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    this.downloaded = true,
    this.videoId,
    this.thumbnailUrl,
    this.localPath,
  });

  Song copyWith({
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    bool? downloaded,
    String? videoId,
    String? thumbnailUrl,
    String? localPath,
  }) =>
      Song(
        id: id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        duration: duration ?? this.duration,
        downloaded: downloaded ?? this.downloaded,
        videoId: videoId ?? this.videoId,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
        localPath: localPath ?? this.localPath,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'durationSeconds': duration.inSeconds,
        'downloaded': downloaded,
        'videoId': videoId,
        'thumbnailUrl': thumbnailUrl,
        'localPath': localPath,
      };

  factory Song.fromJson(Map<String, dynamic> json) => Song(
        id: json['id'] as String,
        title: (json['title'] as String?) ?? 'Sem título',
        artist: (json['artist'] as String?) ?? 'Artista desconhecido',
        album: (json['album'] as String?) ?? 'Biblioteca',
        duration: Duration(seconds: (json['durationSeconds'] as num?)?.toInt() ?? 0),
        downloaded: (json['downloaded'] as bool?) ?? false,
        videoId: json['videoId'] as String?,
        thumbnailUrl: json['thumbnailUrl'] as String?,
        localPath: json['localPath'] as String?,
      );
}

class Playlist {
  final String id, name;
  final List<String> songIds;
  final DateTime updatedAt;

  const Playlist({
    required this.id,
    required this.name,
    required this.songIds,
    required this.updatedAt,
  });

  Playlist copyWith({String? name, List<String>? songIds}) => Playlist(
        id: id,
        name: name ?? this.name,
        songIds: songIds ?? this.songIds,
        updatedAt: DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songIds': songIds,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Playlist.fromJson(Map<String, dynamic> json) => Playlist(
        id: json['id'] as String,
        name: (json['name'] as String?) ?? 'Playlist',
        songIds: (json['songIds'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
      );
}

enum DownloadStatus { downloading, queued, completed, failed }

class DownloadTask {
  final String id;
  final Song song;
  final DownloadStatus status;
  final int received, total; // bytes
  final String? localPath;
  final String? errorMessage;

  const DownloadTask({
    required this.id,
    required this.song,
    required this.status,
    this.received = 0,
    this.total = 0,
    this.localPath,
    this.errorMessage,
  });

  double get progress => total == 0 ? 0 : (received / total).clamp(0.0, 1.0);

  DownloadTask copyWith({
    DownloadStatus? status,
    int? received,
    int? total,
    String? localPath,
    String? errorMessage,
  }) =>
      DownloadTask(
        id: id,
        song: song,
        status: status ?? this.status,
        received: received ?? this.received,
        total: total ?? this.total,
        localPath: localPath ?? this.localPath,
        errorMessage: errorMessage ?? this.errorMessage,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'song': song.toJson(),
        'status': status.name,
        'received': received,
        'total': total,
        'localPath': localPath,
        'errorMessage': errorMessage,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final rawStatus = (json['status'] as String?) ?? 'queued';
    final parsedStatus = DownloadStatus.values.firstWhere(
      (s) => s.name == rawStatus,
      orElse: () => DownloadStatus.failed,
    );
    return DownloadTask(
      id: json['id'] as String,
      song: Song.fromJson(json['song'] as Map<String, dynamic>),
      status: parsedStatus,
      received: (json['received'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      localPath: json['localPath'] as String?,
      errorMessage: json['errorMessage'] as String?,
    );
  }
}
