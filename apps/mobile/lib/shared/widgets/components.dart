import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../models/models.dart';
import '../providers.dart';

const playlistIconOptions = <String, IconData>{
  'music_note': Icons.music_note_rounded,
  'album': Icons.album_rounded,
  'graphic_eq': Icons.graphic_eq_rounded,
  'headphones': Icons.headphones_rounded,
  'favorite': Icons.favorite_rounded,
  'local_fire': Icons.local_fire_department_rounded,
  'bolt': Icons.bolt_rounded,
  'nightlight': Icons.nightlight_round,
  'directions_car': Icons.directions_car_rounded,
  'fitness': Icons.fitness_center_rounded,
  'star': Icons.star_rounded,
  'radio': Icons.radio_rounded,
};

const playlistColorOptions = <int>[
  0xFF6366F1,
  0xFF8E2DE2,
  0xFFEC4899,
  0xFFFF512F,
  0xFFF59E0B,
  0xFF10B981,
  0xFF06B6D4,
  0xFF3B82F6,
];

IconData iconDataForName(String? name, {IconData fallback = Icons.music_note_rounded}) {
  if (name == null) return fallback;
  return playlistIconOptions[name] ?? fallback;
}

/// Artistic cover supporting local image file, remote thumbnail URL,
/// custom icon/color (for playlists), or vibrant gradient placeholder.
class Cover extends StatelessWidget {
  final String seed;
  final double? size;
  final double radius;
  final String? imagePath;
  final String? imageUrl;
  final String? iconName;
  final int? colorValue;

  const Cover({
    super.key,
    required this.seed,
    this.size,
    this.radius = Tk.rSm,
    this.imagePath,
    this.imageUrl,
    this.iconName,
    this.colorValue,
  });

  static const _palettes = [
    [Color(0xFFFF512F), Color(0xFFDD2476)], // Sunset Ember / Neon Coral
    [Color(0xFF8E2DE2), Color(0xFF4A00E0)], // Electric Purple / Cosmic
    [Color(0xFF00C9FF), Color(0xFF92FE9D)], // Cyber Neon Mint
    [Color(0xFFFC466B), Color(0xFF3F5EFB)], // Ultra Violet Pink
    [Color(0xFF11998E), Color(0xFF38EF7D)], // Radiant Emerald
    [Color(0xFFFF8008), Color(0xFFFFC837)], // Golden Amber
    [Color(0xFFF857A6), Color(0xFFFF5858)], // Hot Pink / Crimson
    [Color(0xFF4776E6), Color(0xFF8E54E9)], // Hyper Indigo Violet
    [Color(0xFF0BA360), Color(0xFF3CBA92)], // Forest Glow
    [Color(0xFF654EA3), Color(0xFFEAAFC8)], // Lavender Blush
    [Color(0xFFFA709A), Color(0xFFFEE140)], // Warm Sunrise
    [Color(0xFF30CFD0), Color(0xFF330867)], // Ocean Horizon
  ];

  static List<Color> _paletteFor(String s, int? colorValue) {
    if (colorValue != null) {
      final base = Color(colorValue);
      final hsl = HSLColor.fromColor(base);
      final darker = hsl.withLightness((hsl.lightness - 0.16).clamp(0.05, 0.9)).toColor();
      return [base, darker];
    }
    final idx = s.hashCode.abs() % _palettes.length;
    return _palettes[idx];
  }

  static IconData _iconFor(String s, String? iconName) {
    if (iconName != null && playlistIconOptions.containsKey(iconName)) {
      return playlistIconOptions[iconName]!;
    }
    const icons = [
      Icons.music_note_rounded,
      Icons.album_rounded,
      Icons.graphic_eq_rounded,
      Icons.headphones_rounded,
      Icons.audiotrack_rounded,
      Icons.radio_rounded,
    ];
    final idx = (s.hashCode.abs() ~/ 7) % icons.length;
    return icons[idx];
  }

  @override
  Widget build(BuildContext context) {
    final colors = _paletteFor(seed, colorValue);
    final icon = _iconFor(seed, iconName);
    final dimension = size ?? 64.0;

    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: 0.28),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.22),
                ],
              ),
            ),
          ),
          Center(
            child: Container(
              padding: EdgeInsets.all(dimension * 0.11),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.22),
                border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1),
              ),
              child: Icon(
                icon,
                color: Colors.white.withValues(alpha: 0.94),
                size: dimension * 0.38,
              ),
            ),
          ),
        ],
      ),
    );

    Widget content = fallback;
    final hasLocalFile =
        imagePath != null && imagePath!.isNotEmpty && File(imagePath!).existsSync();
    if (hasLocalFile) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.file(
          File(imagePath!),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        ),
      );
    } else if (imageUrl != null && imageUrl!.isNotEmpty) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          imageUrl!,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        ),
      );
    }

    final box = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: content,
    );

    return size == null ? AspectRatio(aspectRatio: 1, child: box) : SizedBox.square(dimension: size, child: box);
  }
}

/// Intuitive download status icon used across SongTile and other views.
class SongDownloadStatusIcon extends ConsumerWidget {
  final Song song;
  final bool interactive;

  const SongDownloadStatusIcon({
    super.key,
    required this.song,
    this.interactive = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final task = ref.watch(
      downloadsProvider.select(
        (list) {
          for (final t in list) {
            if (t.song.id == song.id) return t;
          }
          return null;
        },
      ),
    );

    if (song.downloaded || task?.status == DownloadStatus.completed) {
      return const Tooltip(
        message: 'Baixada',
        child: Icon(
          Icons.check_circle_rounded,
          size: 20,
          color: Color(0xFF22C55E),
        ),
      );
    }

    if (task?.status == DownloadStatus.downloading) {
      return Tooltip(
        message: 'Baixando…',
        child: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            value: task!.progress > 0 ? task.progress : null,
            color: cs.primary,
          ),
        ),
      );
    }

    if (task?.status == DownloadStatus.queued) {
      return const Tooltip(
        message: 'Na fila de download',
        child: Icon(
          Icons.schedule_rounded,
          size: 20,
          color: Color(0xFFF59E0B),
        ),
      );
    }

    if (task?.status == DownloadStatus.failed) {
      final icon = Icon(Icons.error_rounded, size: 20, color: cs.error);
      if (!interactive) return Tooltip(message: 'Erro ao baixar', child: icon);
      return IconButton(
        icon: icon,
        tooltip: 'Erro no download — tocar para tentar de novo',
        visualDensity: VisualDensity.compact,
        onPressed: () => ref.read(downloadsProvider.notifier).retry(task!.id),
      );
    }

    final icon = Icon(
      Icons.download_for_offline_outlined,
      size: 20,
      color: cs.onSurfaceVariant,
    );
    if (!interactive) return Tooltip(message: 'Não baixada', child: icon);
    return IconButton(
      icon: icon,
      tooltip: 'Baixar música',
      visualDensity: VisualDensity.compact,
      onPressed: () => ref.read(downloadsProvider.notifier).enqueue(song),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback? onAction;
  final String actionLabel;
  const SectionHeader(this.title, {super.key, this.onAction, this.actionLabel = 'Ver tudo'});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s16, Tk.s24, Tk.s8, Tk.s8),
        child: Row(children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          if (onAction != null) TextButton(onPressed: onAction, child: Text(actionLabel)),
        ]),
      );
}

class AppIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  const AppIconButton({super.key, required this.icon, required this.tooltip, this.onPressed, this.size = 24});
  @override
  Widget build(BuildContext context) => IconButton(icon: Icon(icon, size: size), tooltip: tooltip, onPressed: onPressed);
}

class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool outlined;
  const AppButton(this.label, {super.key, this.onPressed, this.outlined = false});
  @override
  Widget build(BuildContext context) => outlined
      ? OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              side: BorderSide(color: Theme.of(context).dividerColor),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tk.rMd))),
          child: Text(label))
      : FilledButton(onPressed: onPressed, child: Text(label));
}

class AppSearchBar extends StatelessWidget {
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool autofocus;
  const AppSearchBar({super.key, this.hint = 'Buscar', this.onChanged, this.onTap, this.autofocus = false});
  @override
  Widget build(BuildContext context) => TextField(
        autofocus: autofocus,
        onChanged: onChanged,
        onTap: onTap,
        readOnly: onTap != null,
        decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.search_rounded, size: 22)),
      );
}

class SongTile extends ConsumerWidget {
  final Song song;
  final List<Song> queue;
  final String? playlistId;
  const SongTile({super.key, required this.song, required this.queue, this.playlistId});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final current = ref.watch(playerProvider.select((p) => p.song?.id == song.id));
    final isPlaying = ref.watch(playerProvider.select((p) => p.song?.id == song.id && p.playing));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s8, vertical: 2),
      child: Material(
        color: current ? cs.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(Tk.rMd),
        child: ListTile(
          onTap: () => ref.read(playerProvider.notifier).play(song, queue),
          contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s12),
          leading: Cover(
            seed: song.album,
            size: 48,
            radius: Tk.rSm,
            imagePath: song.coverPath,
            imageUrl: song.thumbnailUrl,
          ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: current ? cs.primary : null,
                fontWeight: current ? FontWeight.w700 : FontWeight.w500,
              ),
        ),
        subtitle: Text(
          '${song.artist} · ${fmtDuration(song.duration)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (isPlaying)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(Icons.graphic_eq_rounded, size: 18, color: cs.primary),
            ),
          SongDownloadStatusIcon(song: song),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded, size: 20),
            tooltip: 'Opções',
            onPressed: () => showSongOptions(context, ref, song, playlistId: playlistId),
          ),
          ]),
        ),
      ),
    );
  }
}

class SongList extends StatelessWidget {
  final List<Song> songs;
  final String? playlistId;
  const SongList(this.songs, {super.key, this.playlistId});
  @override
  Widget build(BuildContext context) => ListView.builder(
        padding: const EdgeInsets.only(bottom: Tk.s16),
        itemCount: songs.length,
        itemBuilder: (_, i) => SongTile(song: songs[i], queue: songs, playlistId: playlistId),
      );
}

class PlaylistCard extends StatelessWidget {
  final Playlist playlist;
  final VoidCallback onTap;
  final VoidCallback onMore;
  const PlaylistCard({super.key, required this.playlist, required this.onTap, required this.onMore});
  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.only(left: Tk.s16, right: Tk.s4),
        leading: Cover(
          seed: playlist.id,
          size: 56,
          radius: Tk.rSm,
          imagePath: playlist.coverPath,
          iconName: playlist.iconName,
          colorValue: playlist.colorValue,
        ),
        title: Text(playlist.name, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text('${playlist.songIds.length} músicas · ${fmtAgo(playlist.updatedAt)}', style: Theme.of(context).textTheme.bodySmall),
        trailing: IconButton(icon: const Icon(Icons.more_vert_rounded, size: 20), tooltip: 'Opções', onPressed: onMore),
      );
}

/// Cover tile with title/subtitle below. Used both in horizontal shelves
/// (fixed [width]) and in a responsive grid (width == null: fills the cell
/// the grid gives it, so the grid — not this widget — owns sizing).
class AlbumCard extends StatelessWidget {
  final String title, subtitle, seed;
  final double? width;
  final VoidCallback? onTap;
  final String? imagePath;
  final String? imageUrl;
  final String? iconName;
  final int? colorValue;

  const AlbumCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.seed,
    this.width,
    this.onTap,
    this.imagePath,
    this.imageUrl,
    this.iconName,
    this.colorValue,
  });

  @override
  Widget build(BuildContext context) {
    final column = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Cover(
        seed: seed,
        size: width,
        radius: Tk.rMd,
        imagePath: imagePath,
        imageUrl: imageUrl,
        iconName: iconName,
        colorValue: colorValue,
      ),
      const SizedBox(height: Tk.s8),
      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 1),
      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
    ]);
    final child = InkWell(onTap: onTap, borderRadius: BorderRadius.circular(Tk.rMd), child: column);
    return width == null ? child : SizedBox(width: width, child: child);
  }
}

class ArtistTile extends StatelessWidget {
  final String name;
  final int songCount;
  const ArtistTile({super.key, required this.name, required this.songCount});
  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s16),
        leading: ClipOval(child: Cover(seed: name, size: 48, radius: 24)),
        title: Text(name, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
        subtitle: Text('$songCount músicas', style: Theme.of(context).textTheme.bodySmall),
      );
}

class DownloadItem extends StatelessWidget {
  final DownloadTask task;
  final VoidCallback? onRetry, onRemove;
  const DownloadItem({super.key, required this.task, this.onRetry, this.onRemove});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget detail;
    switch (task.status) {
      case DownloadStatus.downloading:
        detail = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: Tk.s8),
          TweenAnimationBuilder<double>(
              tween: Tween(end: task.progress),
              duration: const Duration(milliseconds: 400),
              builder: (_, v, __) => ProgressIndicatorBar(value: v)),
          const SizedBox(height: Tk.s4),
          Text('${(task.progress * 100).round()}%  ·  ${fmtMb(task.received)} / ${fmtMb(task.total)}', style: t.bodySmall),
        ]);
      case DownloadStatus.queued:
        detail = Text('Aguardando…', style: t.bodySmall);
      case DownloadStatus.completed:
        detail = Text('Baixada · ${fmtMb(task.total)}', style: t.bodySmall);
      case DownloadStatus.failed:
        final errText = task.errorMessage?.isNotEmpty == true
            ? '${task.errorMessage} Toque para tentar de novo.'
            : 'Falha no download. Toque para tentar de novo.';
        detail = Text(errText, style: t.bodySmall?.copyWith(color: cs.error));
    }
    return ListTile(
      onTap: task.status == DownloadStatus.failed ? onRetry : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s4),
      leading: Cover(
        seed: task.song.album,
        size: 48,
        radius: Tk.rSm,
        imagePath: task.coverPath ?? task.song.coverPath,
        imageUrl: task.song.thumbnailUrl,
      ),
      title: Text(task.song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(task.song.artist, style: t.bodySmall),
        detail,
      ]),
      trailing: task.status == DownloadStatus.completed
          ? const Icon(Icons.check_circle_rounded, color: Color(0xFF22C55E), size: 22)
          : IconButton(
              icon: Icon(
                task.status == DownloadStatus.failed ? Icons.refresh_rounded : Icons.close_rounded,
                size: 20,
                color: task.status == DownloadStatus.failed ? cs.error : null,
              ),
              tooltip: task.status == DownloadStatus.failed ? 'Tentar de novo' : 'Cancelar',
              onPressed: task.status == DownloadStatus.failed ? onRetry : onRemove),
    );
  }
}

class ProgressIndicatorBar extends StatelessWidget {
  final double value;
  const ProgressIndicatorBar({super.key, required this.value});
  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: value, minHeight: 4));
}

/// AppBar action that opens the full player.
class NowPlayingAction extends ConsumerWidget {
  const NowPlayingAction({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSong = ref.watch(playerProvider.select((p) => p.song != null));
    final miniPlayerOn = ref.watch(miniPlayerVisibleProvider);
    if (!hasSong || miniPlayerOn) return const SizedBox.shrink();
    return AppIconButton(icon: Icons.graphic_eq_rounded, tooltip: 'Tocando agora', onPressed: () => context.push('/player'));
  }
}

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(playerProvider);
    final s = p.song;
    final cs = Theme.of(context).colorScheme;

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: s == null
          ? const SizedBox(width: double.infinity)
          : Dismissible(
              key: ValueKey('miniplayer_${s.id}'),
              direction: DismissDirection.horizontal,
              onDismissed: (_) => ref.read(playerProvider.notifier).close(),
              background: Container(
                margin: const EdgeInsets.symmetric(horizontal: Tk.s12, vertical: Tk.s4),
                padding: const EdgeInsets.symmetric(horizontal: Tk.s16),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: cs.error.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(Tk.rMd),
                ),
                child: Icon(Icons.close_rounded, color: cs.error),
              ),
              secondaryBackground: Container(
                margin: const EdgeInsets.symmetric(horizontal: Tk.s12, vertical: Tk.s4),
                padding: const EdgeInsets.symmetric(horizontal: Tk.s16),
                alignment: Alignment.centerRight,
                decoration: BoxDecoration(
                  color: cs.error.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(Tk.rMd),
                ),
                child: Icon(Icons.close_rounded, color: cs.error),
              ),
              child: Container(
                margin: const EdgeInsets.fromLTRB(Tk.s12, Tk.s4, Tk.s12, Tk.s8),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(Tk.rMd),
                  border: Border.all(color: Theme.of(context).dividerColor),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => context.push('/player'),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(Tk.s8, Tk.s8, Tk.s4, Tk.s8),
                        child: Row(children: [
                          Hero(
                            tag: 'cover',
                            child: Cover(
                              seed: s.album,
                              size: 42,
                              radius: Tk.rSm,
                              imagePath: s.coverPath,
                              imageUrl: s.thumbnailUrl,
                            ),
                          ),
                          const SizedBox(width: Tk.s12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(
                                s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                s.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ]),
                          ),
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: cs.primary.withValues(alpha: 0.16),
                            ),
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: cs.primary,
                                size: 24,
                              ),
                              tooltip: p.playing ? 'Pausar' : 'Tocar',
                              onPressed: ref.read(playerProvider.notifier).toggle,
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.skip_next_rounded, color: cs.onSurfaceVariant, size: 22),
                            tooltip: 'Próxima',
                            onPressed: () => ref.read(playerProvider.notifier).skip(1),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: cs.onSurfaceVariant, size: 20),
                            tooltip: 'Fechar player',
                            onPressed: ref.read(playerProvider.notifier).close,
                          ),
                        ]),
                      ),
                      LinearProgressIndicator(
                        value: (p.position.inMilliseconds / (s.duration.inMilliseconds == 0 ? 1 : s.duration.inMilliseconds))
                            .clamp(0.0, 1.0),
                        minHeight: 2.5,
                        color: cs.primary,
                        backgroundColor: Theme.of(context).dividerColor.withValues(alpha: 0.35),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}

// ---- States ----
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title, message;
  final String? actionLabel;
  final VoidCallback? onAction;
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.actionLabel, this.onAction});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
            padding: const EdgeInsets.all(Tk.s32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                ),
                child: Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(height: Tk.s24),
              Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: Tk.s8),
              Text(message, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 14), textAlign: TextAlign.center),
              if (actionLabel != null) ...[
                const SizedBox(height: Tk.s24),
                SizedBox(width: 220, child: AppButton(actionLabel!, onPressed: onAction)),
              ],
            ])),
      );
}

class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorState({super.key, required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => EmptyState(
      icon: Icons.error_outline_rounded,
      title: 'Algo deu errado',
      message: message,
      actionLabel: 'Tentar novamente',
      onAction: onRetry);
}

/// Skeleton rows
class LoadingState extends StatelessWidget {
  final int rows;
  const LoadingState({super.key, this.rows = 8});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).dividerColor;
    Widget bar(double w, double h) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)));
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows,
      itemBuilder: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s8),
        child: Row(children: [
          Container(width: 48, height: 48, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(Tk.rSm))),
          const SizedBox(width: Tk.s12),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(160, 12), const SizedBox(height: 8), bar(100, 10)]),
        ]),
      ),
    );
  }
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(Tk.s16, Tk.s8, Tk.s16, 0),
        padding: const EdgeInsets.all(Tk.s12),
        decoration: BoxDecoration(
            color: const Color(0xFFE65100).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(Tk.rMd),
            border: Border.all(color: const Color(0xFFFF9800).withValues(alpha: 0.3))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.cloud_off_rounded, size: 22, color: Color(0xFFFF9800)),
          const SizedBox(width: Tk.s12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Modo offline',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFFFFB74D))),
            const SizedBox(height: 2),
            Text(
                'Sua biblioteca e suas músicas baixadas continuam disponíveis normalmente. Importações e novos downloads precisam de conexão.',
                style: Theme.of(context).textTheme.bodySmall),
          ])),
        ]),
      );
}

// ---- Dialogs / sheets ----
Future<String?> showNameDialog(BuildContext context, {required String title, String initial = '', required String confirm}) async {
  final c = TextEditingController(text: initial);
  try {
    final v = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Nome da playlist'),
          onSubmitted: (val) => Navigator.pop(dialogCtx, val.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(dialogCtx, c.text.trim()), child: Text(confirm)),
        ],
      ),
    );
    return (v == null || v.isEmpty) ? null : v;
  } finally {
    c.dispose();
  }
}

Future<bool> confirmDialog(BuildContext context, {required String title, required String message, required String confirm}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(title: Text(title), content: Text(message), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(context, true), child: Text(confirm)),
      ]),
    ) ??
    false;

void showSongOptions(BuildContext context, WidgetRef ref, Song song, {String? playlistId}) {
  showModalBottomSheet(
    context: context,
    builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(leading: Cover(seed: song.album, size: 44, radius: Tk.rSm), title: Text(song.title), subtitle: Text(song.artist)),
      const Divider(),
      ListTile(
          leading: const Icon(Icons.playlist_add_rounded),
          title: const Text('Adicionar à playlist'),
          onTap: () {
            Navigator.pop(sheet);
            showAddToPlaylist(context, ref, song);
          }),
      if (!song.downloaded)
        ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Baixar'),
            onTap: () {
              ref.read(downloadsProvider.notifier).enqueue(song);
              Navigator.pop(sheet);
            }),
      if (playlistId != null)
        ListTile(
            leading: const Icon(Icons.playlist_remove_rounded),
            title: const Text('Remover desta playlist'),
            onTap: () {
              ref.read(playlistsProvider.notifier).removeSong(playlistId, song.id);
              Navigator.pop(sheet);
            }),
      ListTile(
          leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
          title: Text('Remover da biblioteca', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          onTap: () {
            ref.read(songsProvider.notifier).removeSong(song.id);
            Navigator.pop(sheet);
          }),
    ])),
  );
}

void showAddToPlaylist(BuildContext context, WidgetRef ref, Song song) {
  showModalBottomSheet(
    context: context,
    builder: (sheet) => Consumer(builder: (_, ref, __) {
      final lists = ref.watch(playlistsProvider);
      return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
            padding: const EdgeInsets.all(Tk.s16),
            child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Adicionar à playlist', style: Theme.of(context).textTheme.titleMedium))),
        ListTile(
            leading: const Icon(Icons.add_rounded),
            title: const Text('Nova playlist'),
            onTap: () async {
              final name = await showNameDialog(context, title: 'Nova playlist', confirm: 'Criar');
              if (name != null) {
                final created = ref.read(playlistsProvider.notifier).create(name);
                ref.read(playlistsProvider.notifier).addSong(created.id, song.id);
              }
              if (sheet.mounted) Navigator.pop(sheet);
            }),
        for (final p in lists)
          ListTile(
              leading: Cover(seed: p.id, size: 40, radius: Tk.rSm),
              title: Text(p.name),
              subtitle: Text('${p.songIds.length} músicas'),
              onTap: () {
                ref.read(playlistsProvider.notifier).addSong(p.id, song.id);
                Navigator.pop(sheet);
              }),
      ]));
    }),
  );
}
