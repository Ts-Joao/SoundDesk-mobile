import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/models/models.dart';
import '../../shared/providers.dart';
import '../../shared/widgets/components.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  String get _greeting {
    final h = DateTime.now().hour;
    return h < 12 ? 'Bom dia' : h < 18 ? 'Boa tarde' : 'Boa noite';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsProvider);
    final playlists = ref.watch(playlistsProvider);
    final downloads = ref
        .watch(downloadsProvider)
        .where((d) => d.status == DownloadStatus.downloading || d.status == DownloadStatus.queued)
        .toList();
    final offline = ref.watch(offlineProvider);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.primary,
                boxShadow: [
                  BoxShadow(
                    color: cs.primary.withValues(alpha: 0.6),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
            Text(_greeting),
          ],
        ),
        actions: [
          const NowPlayingAction(),
          AppIconButton(icon: Icons.search_rounded, tooltip: 'Buscar', onPressed: () => context.push('/search')),
          AppIconButton(icon: Icons.settings_outlined, tooltip: 'Configurações', onPressed: () => context.push('/settings')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: Tk.s32), children: [
        if (offline) const OfflineBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s16, Tk.s12, Tk.s16, Tk.s4),
          child: Container(
            padding: const EdgeInsets.all(Tk.s16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  cs.primary.withValues(alpha: 0.22),
                  cs.secondary.withValues(alpha: 0.14),
                ],
              ),
              borderRadius: BorderRadius.circular(Tk.rLg),
              border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Importar do Spotify ou YouTube', style: t.titleMedium),
                const SizedBox(height: Tk.s4),
                Text(
                  'Cole o link de uma playlist ou música para buscar e baixar no dispositivo.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: Tk.s12),
                Row(
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      onPressed: () => context.go('/import'),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('Importar link'),
                    ),
                    const SizedBox(width: Tk.s8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: () => context.push('/search'),
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: const Text('Buscar música'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        songs.when(
          loading: () => const SizedBox(height: 220, child: LoadingState(rows: 3)),
          error: (e, _) =>
              ErrorState(message: 'Não foi possível carregar sua biblioteca.', onRetry: () => ref.invalidate(songsProvider)),
          data: (all) {
            final recent = all.take(6).toList();
            if (recent.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SectionHeader('Adicionadas recentemente'),
              SizedBox(
                height: 195,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Tk.s16),
                  itemCount: recent.length,
                  separatorBuilder: (_, __) => const SizedBox(width: Tk.s16),
                  itemBuilder: (_, i) => AlbumCard(
                    width: 140,
                    title: recent[i].title,
                    subtitle: recent[i].artist,
                    seed: recent[i].album,
                    imagePath: recent[i].coverPath,
                    imageUrl: recent[i].thumbnailUrl,
                    onTap: () => ref.read(playerProvider.notifier).play(recent[i], recent),
                  ),
                ),
              ),
            ]);
          },
        ),
        if (downloads.isNotEmpty) ...[
          SectionHeader('Baixando agora', onAction: () => context.go('/downloads'), actionLabel: 'Abrir'),
          for (final d in downloads.take(2)) DownloadItem(task: d, onRemove: () => ref.read(downloadsProvider.notifier).remove(d.id)),
        ],
        SectionHeader('Playlists', onAction: () => context.go('/playlists')),
        if (playlists.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s4),
            child: Card(
              child: ListTile(
                leading: Icon(Icons.queue_music_rounded, color: cs.primary),
                title: const Text('Nenhuma playlist criada'),
                subtitle: const Text('Crie uma playlist ou importe do Spotify/YouTube.'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.go('/playlists'),
              ),
            ),
          )
        else
          SizedBox(
            height: 195,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Tk.s16),
              itemCount: playlists.length,
              separatorBuilder: (_, __) => const SizedBox(width: Tk.s16),
              itemBuilder: (_, i) => AlbumCard(
                width: 140,
                title: playlists[i].name,
                subtitle: '${playlists[i].songIds.length} músicas',
                seed: playlists[i].id,
                imagePath: playlists[i].coverPath,
                iconName: playlists[i].iconName,
                colorValue: playlists[i].colorValue,
                onTap: () => context.push('/playlists/${playlists[i].id}'),
              ),
            ),
          ),
        const SizedBox(height: Tk.s12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tk.s16),
          child: Material(
            color: cs.surfaceContainerHighest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Tk.rMd),
              side: BorderSide(color: Theme.of(context).dividerColor),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: 4),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary.withValues(alpha: 0.14),
                ),
                child: Icon(Icons.library_music_rounded, color: cs.primary, size: 22),
              ),
              title: const Text('Ir para a biblioteca'),
              subtitle: const Text('Explore todas as músicas, álbuns e artistas'),
              trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
              onTap: () => context.go('/library'),
            ),
          ),
        ),
      ]),
    );
  }
}
