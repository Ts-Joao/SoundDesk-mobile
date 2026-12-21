import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/models/models.dart';
import '../../shared/providers.dart';
import '../../shared/widgets/components.dart';

Future<void> playlistOptions(BuildContext context, WidgetRef ref, Playlist p, {bool popAfterDelete = false}) {
  return showModalBottomSheet(
    context: context,
    builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
        leading: Cover(
          seed: p.id,
          size: 40,
          radius: Tk.rSm,
          imagePath: p.coverPath,
          iconName: p.iconName,
          colorValue: p.colorValue,
        ),
        title: Text(p.name, style: Theme.of(context).textTheme.titleMedium),
      ),
      const Divider(),
      ListTile(leading: const Icon(Icons.palette_outlined), title: const Text('Personalizar (ícone, cor e foto)'), onTap: () {
        Navigator.pop(sheet);
        if (!context.mounted) return;
        showPlaylistCustomizeSheet(context, p);
      }),
      ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Renomear'), onTap: () async {
        Navigator.pop(sheet);
        if (!context.mounted) return;
        final n = await showNameDialog(context, title: 'Renomear playlist', initial: p.name, confirm: 'Salvar');
        if (n != null && context.mounted) ref.read(playlistsProvider.notifier).rename(p.id, n);
      }),
      ListTile(leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
          title: Text('Excluir', style: TextStyle(color: Theme.of(context).colorScheme.error)), onTap: () async {
        Navigator.pop(sheet);
        if (!context.mounted) return;
        final ok = await confirmDialog(context, title: 'Excluir playlist?', message: 'As músicas continuam na sua biblioteca.', confirm: 'Excluir');
        if (ok && context.mounted) {
          ref.read(playlistsProvider.notifier).delete(p.id);
          if (popAfterDelete) context.pop();
        }
      }),
    ])),
  );
}

Future<void> showPlaylistCustomizeSheet(BuildContext context, Playlist playlist) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => SafeArea(child: _PlaylistCustomizeSheet(playlist: playlist)),
  );
}

class _PlaylistCustomizeSheet extends ConsumerStatefulWidget {
  final Playlist playlist;
  const _PlaylistCustomizeSheet({required this.playlist});

  @override
  ConsumerState<_PlaylistCustomizeSheet> createState() => _PlaylistCustomizeSheetState();
}

class _PlaylistCustomizeSheetState extends ConsumerState<_PlaylistCustomizeSheet> {
  late String? _iconName = widget.playlist.iconName;
  late int? _colorValue = widget.playlist.colorValue;
  late String? _coverPath = widget.playlist.coverPath;
  bool _clearCover = false;

  Future<void> _pickPhoto() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      final path = files.isNotEmpty ? files.first.path : null;
      if (path != null && path.isNotEmpty && mounted) {
        setState(() {
          _coverPath = path;
          _clearCover = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível selecionar a imagem.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.all(Tk.s16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Cover(
                seed: widget.playlist.id,
                size: 64,
                radius: Tk.rMd,
                imagePath: _clearCover ? null : _coverPath,
                iconName: _iconName,
                colorValue: _colorValue,
              ),
              const SizedBox(width: Tk.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Personalizar playlist', style: t.titleMedium),
                    const SizedBox(height: 2),
                    Text(widget.playlist.name, style: t.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Tk.s16),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _pickPhoto,
                icon: const Icon(Icons.photo_outlined, size: 18),
                label: const Text('Escolher foto'),
              ),
              if (_coverPath != null && !_clearCover) ...[
                const SizedBox(width: Tk.s8),
                TextButton(
                  onPressed: () => setState(() {
                    _coverPath = null;
                    _clearCover = true;
                  }),
                  child: const Text('Remover foto'),
                ),
              ],
            ],
          ),
          const SizedBox(height: Tk.s16),
          Text('Cor', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Tk.s8),
          Wrap(
            spacing: Tk.s8,
            runSpacing: Tk.s8,
            children: [
              for (final colorVal in playlistColorOptions)
                InkWell(
                  onTap: () => setState(() => _colorValue = colorVal),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Color(colorVal),
                      shape: BoxShape.circle,
                      border: _colorValue == colorVal
                          ? Border.all(color: Colors.white, width: 2.5)
                          : null,
                    ),
                    child: _colorValue == colorVal
                        ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Tk.s16),
          Text('Ícone', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Tk.s8),
          Wrap(
            spacing: Tk.s8,
            runSpacing: Tk.s8,
            children: [
              for (final entry in playlistIconOptions.entries)
                InkWell(
                  onTap: () => setState(() => _iconName = entry.key),
                  borderRadius: BorderRadius.circular(Tk.rSm),
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: _iconName == entry.key
                          ? cs.primary.withValues(alpha: 0.2)
                          : cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(Tk.rSm),
                      border: Border.all(
                        color: _iconName == entry.key
                            ? cs.primary
                            : Theme.of(context).dividerColor,
                      ),
                    ),
                    child: Icon(
                      entry.value,
                      size: 22,
                      color: _iconName == entry.key ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: Tk.s24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: Tk.s12),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    ref.read(playlistsProvider.notifier).customize(
                          widget.playlist.id,
                          iconName: _iconName,
                          colorValue: _colorValue,
                          coverPath: _coverPath,
                          clearCoverPath: _clearCover,
                        );
                    Navigator.pop(context);
                  },
                  child: const Text('Salvar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(playlistsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Playlists'), actions: [
        const NowPlayingAction(),
        AppIconButton(icon: Icons.file_download_outlined, tooltip: 'Importar playlist', onPressed: () => context.go('/import')),
      ]),
      floatingActionButton: Container(
        decoration: BoxDecoration(
          gradient: Tk.primaryGradient,
          borderRadius: BorderRadius.circular(Tk.rFull),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FloatingActionButton.extended(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          focusElevation: 0,
          hoverElevation: 0,
          highlightElevation: 0,
          onPressed: () async {
            final n = await showNameDialog(context, title: 'Nova playlist', confirm: 'Criar');
            if (n != null) ref.read(playlistsProvider.notifier).create(n);
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Nova playlist', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ),
      body: lists.isEmpty
          ? EmptyState(icon: Icons.queue_music_rounded, title: 'Nenhuma playlist ainda',
              message: 'Crie uma playlist para organizar suas músicas.', actionLabel: 'Nova playlist',
              onAction: () async {
                final n = await showNameDialog(context, title: 'Nova playlist', confirm: 'Criar');
                if (n != null) ref.read(playlistsProvider.notifier).create(n);
              })
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88), itemCount: lists.length,
              itemBuilder: (_, i) => PlaylistCard(playlist: lists[i], onTap: () => context.push('/playlists/${lists[i].id}'),
                  onMore: () => playlistOptions(context, ref, lists[i])),
            ),
    );
  }
}
