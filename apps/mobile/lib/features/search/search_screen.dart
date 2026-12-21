import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../shared/models/api_models.dart';
import '../../shared/models/models.dart';
import '../../shared/providers.dart';
import '../../shared/widgets/components.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  String _q = '';
  Timer? _debounce;
  CancelToken? _cancelToken;
  bool _onlineLoading = false;
  String? _onlineError;
  List<SearchTrackItem> _onlineResults = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() => _q = value);
    _debounce?.cancel();
    _cancelToken?.cancel();

    final trimmed = value.trim();
    if (trimmed.length < 2 || ref.read(offlineProvider)) {
      setState(() {
        _onlineLoading = false;
        _onlineError = null;
        _onlineResults = const [];
      });
      return;
    }

    setState(() {
      _onlineLoading = true;
      _onlineError = null;
    });

    _debounce = Timer(const Duration(milliseconds: 400), () {
      _runOnlineSearch(trimmed);
    });
  }

  Future<void> _runOnlineSearch(String query) async {
    final token = CancelToken();
    _cancelToken = token;

    try {
      final results = await ref
          .read(searchRepositoryProvider)
          .search(query, limit: 10, cancelToken: token);
      if (!mounted || token.isCancelled) return;
      setState(() {
        _onlineLoading = false;
        _onlineResults = results;
      });
    } on ApiException catch (e) {
      if (!mounted || e.code == 'CANCELLED') return;
      setState(() {
        _onlineLoading = false;
        _onlineError = e.message;
      });
    } catch (e) {
      if (!mounted || token.isCancelled) return;
      setState(() {
        _onlineLoading = false;
        _onlineError = e.toString();
      });
    }
  }

  void _downloadOnlineItem(SearchTrackItem item) {
    final song = Song(
      id: 'yt_${item.videoId}',
      title: item.title,
      artist: (item.artist?.trim().isNotEmpty == true)
          ? item.artist!.trim()
          : 'YouTube',
      album: 'YouTube',
      duration: Duration(seconds: item.duration ?? 0),
      downloaded: false,
      videoId: item.videoId,
      thumbnailUrl: item.thumbnailUrl,
    );
    ref.read(songsProvider.notifier).addSongs([song]);
    ref.read(downloadsProvider.notifier).enqueue(song);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Download iniciado: ${item.title}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(songsProvider).valueOrNull ?? [];
    final playlists = ref.watch(playlistsProvider);
    final offline = ref.watch(offlineProvider);
    final q = _q.trim().toLowerCase();

    bool m(String s) => s.toLowerCase().contains(q);
    final rs = q.isEmpty ? <Song>[] : songs.where((s) => m(s.title) || m(s.artist)).toList();
    final artists = q.isEmpty ? <String>[] : songs.map((s) => s.artist).toSet().where(m).toList();
    final albums = q.isEmpty ? <String>[] : songs.map((s) => s.album).toSet().where(m).toList();
    final pls = q.isEmpty ? <Playlist>[] : playlists.where((p) => m(p.name)).toList();
    final hasLocal = rs.isNotEmpty || artists.isNotEmpty || albums.isNotEmpty || pls.isNotEmpty;
    final hasOnline = _onlineLoading || _onlineError != null || _onlineResults.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: Tk.s16),
          child: AppSearchBar(
            hint: 'Músicas, artistas ou buscar online',
            autofocus: true,
            onChanged: _onQueryChanged,
          ),
        ),
      ),
      body: q.isEmpty
          ? const EmptyState(
              icon: Icons.search_rounded,
              title: 'Buscar músicas',
              message: 'Encontre na sua biblioteca local ou busque novas faixas no YouTube.',
            )
          : (!hasLocal && !hasOnline)
              ? EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Nada encontrado',
                  message: 'Não há resultados para "$_q".',
                )
              : ListView(
                  children: [
                    if (offline) const OfflineBanner(),
                    if (rs.isNotEmpty) ...[
                      const SectionHeader('Músicas na biblioteca'),
                      for (final s in rs) SongTile(song: s, queue: rs),
                    ],
                    if (artists.isNotEmpty) ...[
                      const SectionHeader('Artistas'),
                      for (final a in artists)
                        ArtistTile(
                          name: a,
                          songCount: songs.where((s) => s.artist == a).length,
                        ),
                    ],
                    if (albums.isNotEmpty) ...[
                      const SectionHeader('Álbuns'),
                      for (final a in albums)
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s16),
                          leading: Cover(seed: a, size: 48),
                          title: Text(a),
                          subtitle: Text(
                            songs.firstWhere((s) => s.album == a).artist,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                    if (pls.isNotEmpty) ...[
                      const SectionHeader('Playlists'),
                      for (final p in pls)
                        PlaylistCard(
                          playlist: p,
                          onTap: () => context.push('/playlists/${p.id}'),
                          onMore: () {},
                        ),
                    ],
                    if (!offline && q.length >= 2) ...[
                      const SectionHeader('Resultados online (YouTube)'),
                      if (_onlineLoading)
                        const Padding(
                          padding: EdgeInsets.all(Tk.s24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_onlineError != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s8),
                          child: ListTile(
                            leading: Icon(Icons.error_outline_rounded, color: Theme.of(context).colorScheme.error),
                            title: Text(_onlineError!),
                            trailing: TextButton(
                              onPressed: () => _runOnlineSearch(_q.trim()),
                              child: const Text('Tentar'),
                            ),
                          ),
                        )
                      else
                        for (final item in _onlineResults)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s4),
                            leading: Cover(
                              seed: item.videoId,
                              size: 48,
                              radius: Tk.rSm,
                              imageUrl: item.thumbnailUrl,
                            ),
                            title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${item.artist ?? 'YouTube'} · ${fmtDuration(Duration(seconds: item.duration ?? 0))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.download_for_offline_outlined),
                              tooltip: 'Baixar música',
                              onPressed: () => _downloadOnlineItem(item),
                            ),
                            onTap: () => _downloadOnlineItem(item),
                          ),
                    ],
                  ],
                ),
    );
  }
}
