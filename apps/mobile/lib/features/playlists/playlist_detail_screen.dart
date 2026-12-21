import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/providers.dart';
import '../../shared/services/audio_download_service.dart';
import '../../shared/widgets/components.dart';
import 'playlists_screen.dart';

class PlaylistDetailScreen extends ConsumerWidget {
  final String id;
  const PlaylistDetailScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(playlistsProvider).where((e) => e.id == id).firstOrNull;
    final all = ref.watch(songsProvider).valueOrNull ?? [];
    if (p == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    final songs = [for (final sid in p.songIds) ...all.where((s) => s.id == sid)];
    final pendingDownloads = songs.where((s) => !s.downloaded).toList();

    return Scaffold(
      appBar: AppBar(actions: [
        AppIconButton(
          icon: Icons.folder_open_rounded,
          tooltip: 'Abrir pasta da playlist',
          onPressed: () => _showPlaylistFolderDialog(context, ref, p.name),
        ),
        AppIconButton(
          icon: Icons.more_vert_rounded,
          tooltip: 'Opções',
          onPressed: () => playlistOptions(context, ref, p, popAfterDelete: true),
        ),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(Tk.s16),
          child: Row(children: [
            Cover(
              seed: p.id,
              size: 96,
              radius: Tk.rMd,
              imagePath: p.coverPath,
              iconName: p.iconName,
              colorValue: p.colorValue,
            ),
            const SizedBox(width: Tk.s16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: Tk.s4),
              Text('${songs.length} músicas', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: Tk.s12),
              Wrap(spacing: Tk.s8, runSpacing: Tk.s8, children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: songs.isEmpty ? null : () => ref.read(playerProvider.notifier).play(songs.first, songs),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Tocar'),
                ),
                if (pendingDownloads.isNotEmpty)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () {
                      final dl = ref.read(downloadsProvider.notifier);
                      for (final s in pendingDownloads) {
                        dl.enqueue(s);
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${pendingDownloads.length} música(s) adicionada(s) aos downloads.')),
                      );
                      context.go('/downloads');
                    },
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Baixar todas'),
                  ),
              ]),
            ])),
          ]),
        ),
        Expanded(
          child: songs.isEmpty
              ? const EmptyState(
                  icon: Icons.music_note_rounded,
                  title: 'Playlist vazia',
                  message: 'Use o menu de uma música para adicioná-la aqui.',
                )
              : SongList(songs, playlistId: p.id),
        ),
      ]),
    );
  }

  Future<void> _showPlaylistFolderDialog(
    BuildContext context,
    WidgetRef ref,
    String playlistName,
  ) async {
    final baseDir = ref.read(storageLocationProvider);
    final dirPath = await AudioDownloadService.resolvePlaylistDirPath(
      baseDir,
      playlistName,
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Pasta da playlist'),
        content: SelectableText(dirPath),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: dirPath));
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Caminho copiado.')),
                );
              }
            },
            child: const Text('Copiar caminho'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }
}
