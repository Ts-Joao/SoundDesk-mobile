import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../shared/providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Widget _group(BuildContext c, String title) => Padding(
      padding: const EdgeInsets.fromLTRB(Tk.s16, Tk.s24, Tk.s16, Tk.s4),
      child: Text(title, style: Theme.of(c).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.1)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final quality = ref.watch(audioQualityProvider);
    final offline = ref.watch(offlineProvider);
    final miniPlayerOn = ref.watch(miniPlayerVisibleProvider);
    final storagePath = ref.watch(storageLocationProvider);
    final songs = ref.watch(songsProvider).valueOrNull ?? const [];
    final downloadedCount = songs.where((s) => s.downloaded).length;
    var usedBytes = 0;
    for (final s in songs) {
      if (s.localPath != null && s.localPath!.isNotEmpty) {
        try {
          final f = File(s.localPath!);
          if (f.existsSync()) usedBytes += f.lengthSync();
        } catch (_) {}
      }
    }
    final cs = Theme.of(context).colorScheme;

    Widget soon(IconData i, String t) => ListTile(enabled: false, leading: Icon(i), title: Text(t), trailing: const Text('Em breve'));

    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(children: [
        _group(context, 'Aparência'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tk.s16, vertical: Tk.s8),
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: ThemeMode.light, label: Text('Claro'), icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Escuro'), icon: Icon(Icons.dark_mode_outlined)),
              ButtonSegment(value: ThemeMode.system, label: Text('Sistema'), icon: Icon(Icons.brightness_auto_outlined)),
            ],
            selected: {mode},
            onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
          ),
        ),

        _group(context, 'Player'),
        SwitchListTile(
          secondary: const Icon(Icons.smart_button_outlined),
          title: const Text('Mostrar mini player'),
          subtitle: const Text('Barra com a música atual acima da navegação'),
          value: miniPlayerOn,
          onChanged: ref.read(miniPlayerVisibleProvider.notifier).set,
        ),

        _group(context, 'Áudio e armazenamento'),
        ListTile(leading: const Icon(Icons.graphic_eq_rounded), title: const Text('Qualidade de áudio'), subtitle: Text(quality),
            onTap: () => showModalBottomSheet(context: context, builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final q in const ['Baixa', 'Média', 'Alta'])
                ListTile(title: Text(q), trailing: q == quality ? Icon(Icons.check_rounded, color: cs.primary) : null,
                    onTap: () { ref.read(audioQualityProvider.notifier).set(q); Navigator.pop(sheet); }),
            ])))),
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: const Text('Local de armazenamento'),
          subtitle: Text(storagePath, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _showStorageSheet(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Espaço usado'),
          subtitle: Text('${fmtMb(usedBytes)} · $downloadedCount música(s) baixada(s)'),
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Gerenciar downloads'),
          subtitle: const Text('Limpar concluídos e falhas'),
          onTap: () {
            ref.read(downloadsProvider.notifier).clearFinished();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Downloads finalizados removidos da lista.')),
            );
          },
        ),

        _group(context, 'Conta e sincronização'),
        soon(Icons.person_outline_rounded, 'Conta'),
        soon(Icons.sync_rounded, 'Sincronização'),
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: const Text('Servidor (API)'),
          subtitle: Text(ref.watch(apiBaseUrlProvider), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _showApiServerSheet(context, ref),
        ),

        _group(context, 'Desenvolvimento'),
        SwitchListTile(secondary: const Icon(Icons.cloud_off_outlined), title: const Text('Simular modo offline'),
            value: offline, onChanged: ref.read(offlineProvider.notifier).set),

        _group(context, 'Sobre'),
        const ListTile(leading: Icon(Icons.info_outline_rounded), title: Text('SoundDesk'), subtitle: Text('Versão 0.1.0')),
      ]),
    );
  }

  void _showStorageSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => Consumer(builder: (_, ref, __) {
        final current = ref.watch(storageLocationProvider);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
          child: SafeArea(child: _StorageEditor(current: current)),
        );
      }),
    );
  }

  void _showApiServerSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => Consumer(builder: (_, ref, __) {
        final current = ref.watch(apiBaseUrlProvider);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(sheet).viewInsets.bottom),
          child: SafeArea(child: _ApiServerEditor(current: current)),
        );
      }),
    );
  }
}

class _StorageEditor extends ConsumerStatefulWidget {
  final String current;
  const _StorageEditor({required this.current});
  @override
  ConsumerState<_StorageEditor> createState() => _StorageEditorState();
}

class _StorageEditorState extends ConsumerState<_StorageEditor> {
  late final _c = TextEditingController(text: widget.current);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _pickDirectory() async {
    try {
      // Uses filesystem path because AudioDownloadService stores files via BaseDirectory.root.
      // ignore: deprecated_member_use
      final selected = await FilePicker.getDirectoryPath(
        dialogTitle: 'Escolher pasta de armazenamento',
        initialDirectory: _c.text.trim().isNotEmpty ? _c.text.trim() : null,
      );
      if (selected != null && selected.trim().isNotEmpty && mounted) {
        setState(() {
          _c.text = selected.trim();
          _error = null;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível abrir o seletor de pastas.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(Tk.s16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Local de armazenamento', style: t.titleMedium),
        const SizedBox(height: Tk.s4),
        Text('As pastas Music, Albums, Playlists, Covers e Downloads ficam dentro deste diretório.', style: t.bodySmall),
        const SizedBox(height: Tk.s16),
        TextField(
          controller: _c,
          decoration: InputDecoration(hintText: '/storage/...', errorText: _error),
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: Tk.s12),
        OutlinedButton.icon(
          onPressed: _pickDirectory,
          icon: const Icon(Icons.drive_folder_upload_outlined, size: 18),
          label: const Text('Escolher pasta'),
        ),
        const SizedBox(height: Tk.s16),
        Wrap(spacing: Tk.s8, runSpacing: Tk.s4, children: [for (final f in storageSubfolders) Chip(label: Text(f), visualDensity: VisualDensity.compact)]),
        const SizedBox(height: Tk.s24),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))),
          const SizedBox(width: Tk.s12),
          Expanded(child: FilledButton(
            onPressed: () async {
              try {
                final moved = await ref
                    .read(storageLocationProvider.notifier)
                    .setAndMigrate(_c.text);
                if (!context.mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      moved > 0
                          ? 'Diretório atualizado ($moved música(s) movida(s)).'
                          : 'Diretório atualizado.',
                    ),
                  ),
                );
              } on FormatException catch (e) {
                if (!mounted) return;
                setState(() => _error = e.message);
              }
            },
            child: const Text('Salvar'),
          )),
        ]),
      ]),
    );
  }
}

class _ApiServerEditor extends ConsumerStatefulWidget {
  final String current;
  const _ApiServerEditor({required this.current});

  @override
  ConsumerState<_ApiServerEditor> createState() => _ApiServerEditorState();
}

class _ApiServerEditorState extends ConsumerState<_ApiServerEditor> {
  late final _c = TextEditingController(text: widget.current);
  String? _error;
  String? _statusMessage;
  bool _testing = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final err = ref.read(apiBaseUrlProvider.notifier).trySet(_c.text);
    if (err != null) {
      setState(() {
        _error = err;
        _statusMessage = null;
      });
      return;
    }

    setState(() {
      _testing = true;
      _error = null;
      _statusMessage = null;
    });

    final sw = Stopwatch()..start();
    try {
      final res = await ref.read(apiClientProvider).checkHealth();
      sw.stop();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusMessage =
            'Conectado (${res['status'] ?? 'ok'}) em ${sw.elapsedMilliseconds} ms';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _error = e.toString();
      });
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
          Text('Servidor (API)', style: t.titleMedium),
          const SizedBox(height: Tk.s4),
          Text(
            'Ex.: http://10.0.2.2:8000/api (emulador) ou http://192.168.1.50:8000/api (Wi-Fi).',
            style: t.bodySmall,
          ),
          const SizedBox(height: Tk.s16),
          TextField(
            controller: _c,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: 'http://192.168.1.50:8000/api',
              errorText: _error,
            ),
            onChanged: (_) => setState(() {
              _error = null;
              _statusMessage = null;
            }),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: Tk.s12),
            Text(
              _statusMessage!,
              style: t.bodySmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: Tk.s16),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _testing ? null : _testConnection,
                icon: _testing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering_rounded, size: 18),
                label: const Text('Testar conexão'),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: Tk.s8),
              FilledButton(
                onPressed: () {
                  final err = ref.read(apiBaseUrlProvider.notifier).trySet(_c.text);
                  if (err != null) {
                    setState(() => _error = err);
                    return;
                  }
                  Navigator.pop(context);
                },
                child: const Text('Salvar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
