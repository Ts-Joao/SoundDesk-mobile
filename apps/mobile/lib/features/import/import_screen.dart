import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../shared/models/api_models.dart';
import '../../shared/providers.dart';
import '../../shared/widgets/components.dart';

class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});
  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool _isValidInput(String raw) {
    final trimmed = raw.trim().toLowerCase();
    return trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('spotify:') ||
        trimmed.contains('spotify.com/') ||
        trimmed.contains('spotify.link/') ||
        trimmed.contains('youtube.com/') ||
        trimmed.contains('youtu.be/');
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    ref.read(importControllerProvider.notifier).importUrl(_c.text);
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(offlineProvider);
    final importAsync = ref.watch(importControllerProvider);
    final isLoading = importAsync.isLoading;
    final valid = _isValidInput(_c.text);
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Importar playlist')),
      body: ListView(
        padding: const EdgeInsets.all(Tk.s16),
        children: [
          if (offline)
            const Padding(
              padding: EdgeInsets.only(bottom: Tk.s16),
              child: OfflineBanner(),
            ),
          Text('Cole o link da playlist ou música', style: textTheme.titleMedium),
          const SizedBox(height: Tk.s4),
          Text(
            'Aceita links do Spotify e do YouTube. As faixas do Spotify são buscadas automaticamente via yt-dlp.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: Tk.s16),
          TextField(
            controller: _c,
            enabled: !isLoading,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (!isLoading && valid && !offline) _submit();
            },
            decoration: InputDecoration(
              hintText: 'https://open.spotify.com/playlist/…',
              suffixIcon: _c.text.isNotEmpty && !isLoading
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _c.clear();
                        ref.read(importControllerProvider.notifier).reset();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: Tk.s16),
          AppButton(
            isLoading ? 'Importando…' : 'Importar',
            onPressed: (!isLoading && valid && !offline) ? _submit : null,
          ),
          const SizedBox(height: Tk.s24),
          importAsync.when(
            loading: () => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Tk.s24),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: Tk.s16),
                    Text(
                      'Extraindo faixas e buscando correspondências…',
                      style: textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            error: (err, _) {
              final message = err is ApiException ? err.message : err.toString();
              return ErrorState(message: message, onRetry: _submit);
            },
            data: (data) {
              if (data == null) return const SizedBox.shrink();

              if (data.playlist != null) {
                return _ImportedPlaylistView(
                  playlist: data.playlist!,
                  saved: data.savedToLibrary,
                  cs: cs,
                  onSaveAndDownload: () {
                    ref
                        .read(importControllerProvider.notifier)
                        .saveCurrentToLibrary(downloadMatched: true);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Playlist salva e downloads iniciados.'),
                      ),
                    );
                    context.go('/downloads');
                  },
                  onSaveOnly: () {
                    ref
                        .read(importControllerProvider.notifier)
                        .saveCurrentToLibrary(downloadMatched: false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Playlist adicionada à sua biblioteca.'),
                      ),
                    );
                  },
                );
              }

              if (data.track != null) {
                return _ImportedTrackView(
                  track: data.track!,
                  saved: data.savedToLibrary,
                  cs: cs,
                  onSaveAndDownload: () {
                    ref
                        .read(importControllerProvider.notifier)
                        .saveCurrentToLibrary(downloadMatched: true);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Música enviada para downloads.')),
                    );
                    context.go('/downloads');
                  },
                );
              }

              return const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }
}

class _ImportedPlaylistView extends StatelessWidget {
  final ImportedPlaylist playlist;
  final bool saved;
  final ColorScheme cs;
  final VoidCallback onSaveAndDownload;
  final VoidCallback onSaveOnly;

  const _ImportedPlaylistView({
    required this.playlist,
    required this.saved,
    required this.cs,
    required this.onSaveAndDownload,
    required this.onSaveOnly,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Tk.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  playlist.name ?? 'Playlist sem nome',
                  style: t.titleMedium,
                ),
                const SizedBox(height: Tk.s4),
                Text(
                  '${playlist.matchedTracks} de ${playlist.totalTracks} músicas encontradas no YouTube',
                  style: t.bodySmall,
                ),
                const SizedBox(height: Tk.s16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: saved || playlist.matchedTracks == 0
                            ? null
                            : onSaveAndDownload,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text(saved ? 'Salva' : 'Salvar e baixar'),
                      ),
                    ),
                    const SizedBox(width: Tk.s8),
                    OutlinedButton(
                      onPressed: saved ? null : onSaveOnly,
                      child: const Text('Só salvar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Tk.s16),
        Text('Faixas (${playlist.tracks.length})', style: t.titleSmall),
        const SizedBox(height: Tk.s8),
        for (final track in playlist.tracks)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              track.matched
                  ? Icons.check_circle_rounded
                  : Icons.error_rounded,
              color: track.matched ? const Color(0xFF22C55E) : cs.error,
            ),
            title: Text(
              track.title ?? 'Sem título',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${track.artist ?? 'Artista desconhecido'} · ${fmtDuration(Duration(seconds: track.duration ?? 0))}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall,
            ),
            trailing: track.matched
                ? Consumer(
                    builder: (ctx, ref, _) => IconButton(
                      icon: const Icon(Icons.download_rounded),
                      tooltip: 'Baixar esta música',
                      onPressed: () {
                        ref.read(importControllerProvider.notifier).downloadSingleTrack(
                              track,
                              album: playlist.name ?? 'Importadas',
                            );
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text('Baixando ${track.title ?? 'música'}…')),
                        );
                      },
                    ),
                  )
                : null,
          ),
      ],
    );
  }
}

class _ImportedTrackView extends StatelessWidget {
  final ImportedTrack track;
  final bool saved;
  final ColorScheme cs;
  final VoidCallback onSaveAndDownload;

  const _ImportedTrackView({
    required this.track,
    required this.saved,
    required this.cs,
    required this.onSaveAndDownload,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  track.matched
                      ? Icons.check_circle_rounded
                      : Icons.warning_amber_rounded,
                  color: track.matched ? cs.primary : cs.error,
                ),
                const SizedBox(width: Tk.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title ?? 'Sem título',
                        style: t.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${track.artist ?? 'Artista desconhecido'} · ${fmtDuration(Duration(seconds: track.duration ?? 0))}',
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Tk.s16),
            FilledButton.icon(
              onPressed: (!track.matched || saved) ? null : onSaveAndDownload,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(
                saved
                    ? 'Enviada para downloads'
                    : (track.matched ? 'Baixar música' : 'Sem correspondência'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
