import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/providers.dart';
import '../../shared/widgets/components.dart';

class AlbumDetailScreen extends ConsumerWidget {
  final String name;
  const AlbumDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final album = ref.watch(albumsProvider).where((a) => a.name == name).firstOrNull;
    if (album == null) return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
    final t = Theme.of(context).textTheme;
    final pendingDownloads = album.songs.where((s) => !s.downloaded).toList();

    return Scaffold(
      appBar: AppBar(actions: const [NowPlayingAction()]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s16, 0, Tk.s16, Tk.s16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Cover(
              seed: album.name,
              size: 100,
              radius: Tk.rMd,
              imagePath: album.songs.first.coverPath,
              imageUrl: album.songs.first.thumbnailUrl,
            ),
            const SizedBox(width: Tk.s16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(album.name, style: t.headlineSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: Tk.s4),
              Text(album.artist, style: t.bodyMedium?.copyWith(color: t.bodySmall?.color)),
              const SizedBox(height: 2),
              Text('${album.songs.length} músicas', style: t.bodySmall),
              const SizedBox(height: Tk.s12),
              Wrap(spacing: Tk.s8, runSpacing: Tk.s8, children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  onPressed: () => ref.read(playerProvider.notifier).play(album.songs.first, album.songs),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('Tocar'),
                ),
                if (pendingDownloads.isNotEmpty)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
                    onPressed: () {
                      final dl = ref.read(downloadsProvider.notifier);
                      for (final s in pendingDownloads) {
                        dl.enqueue(s);
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${pendingDownloads.length} música(s) na fila de download.')),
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
        const Divider(height: 1),
        Expanded(child: SongList(album.songs)),
      ]),
    );
  }
}
