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

class MatchCandidate {
  final String videoId;
  final String title;
  final String? channel;
  final int? duration;
  final String? thumbnailUrl;
  final String youtubeUrl;
  final double score;

  const MatchCandidate({
    required this.videoId,
    required this.title,
    this.channel,
    this.duration,
    this.thumbnailUrl,
    required this.youtubeUrl,
    required this.score,
  });

  factory MatchCandidate.fromJson(Map<String, dynamic> json) => MatchCandidate(
        videoId: json['video_id'] as String,
        title: json['title'] as String,
        channel: json['channel'] as String?,
        duration: (json['duration'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnail_url'] as String?,
        youtubeUrl: json['youtube_url'] as String,
        score: (json['score'] as num?)?.toDouble() ?? 0.0,
      );
}

class MatchResult {
  final bool matched;
  final String query;
  final String? videoId;
  final String? youtubeUrl;
  final String? title;
  final String? channel;
  final int? duration;
  final String? thumbnailUrl;
  final double score;
  final List<MatchCandidate> candidates;
  final String? error;

  const MatchResult({
    required this.matched,
    required this.query,
    this.videoId,
    this.youtubeUrl,
    this.title,
    this.channel,
    this.duration,
    this.thumbnailUrl,
    this.score = 0.0,
    this.candidates = const [],
    this.error,
  });

  factory MatchResult.fromJson(Map<String, dynamic> json) => MatchResult(
        matched: (json['matched'] as bool?) ?? false,
        query: (json['query'] as String?) ?? '',
        videoId: json['video_id'] as String?,
        youtubeUrl: json['youtube_url'] as String?,
        title: json['title'] as String?,
        channel: json['channel'] as String?,
        duration: (json['duration'] as num?)?.toInt(),
        thumbnailUrl: json['thumbnail_url'] as String?,
        score: (json['score'] as num?)?.toDouble() ?? 0.0,
        candidates: (json['candidates'] as List<dynamic>? ?? const [])
            .map((e) => MatchCandidate.fromJson(e as Map<String, dynamic>))
            .toList(),
        error: json['error'] as String?,
      );
}
