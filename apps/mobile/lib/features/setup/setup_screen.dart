import 'package:background_downloader/background_downloader.dart' as bg;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/providers.dart';

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  String _selectedDir = '';
  bool _notificationsGranted = false;
  bool _storageGranted = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedDir = ref.read(storageLocationProvider);
    _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    try {
      final perms = bg.FileDownloader().permissions;
      final notif = await perms.status(bg.PermissionType.notifications);
      final storage =
          await perms.status(bg.PermissionType.androidSharedStorage);
      if (!mounted) return;
      setState(() {
        _notificationsGranted = notif == bg.PermissionStatus.granted;
        _storageGranted = storage == bg.PermissionStatus.granted;
      });
    } catch (_) {}
  }

  Future<void> _requestPermissions() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final perms = bg.FileDownloader().permissions;
      final notif = await perms.request(bg.PermissionType.notifications);
      final storage =
          await perms.request(bg.PermissionType.androidSharedStorage);
      if (!mounted) return;
      setState(() {
        _notificationsGranted = notif == bg.PermissionStatus.granted;
        _storageGranted = storage == bg.PermissionStatus.granted;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível solicitar todas as permissões.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickFolder() async {
    try {
      // Uses filesystem path because AudioDownloadService creates playlist subfolders under BaseDirectory.root.
      // ignore: deprecated_member_use
      final selected = await FilePicker.getDirectoryPath(
        dialogTitle: 'Onde salvar suas playlists?',
        initialDirectory:
            _selectedDir.trim().isNotEmpty ? _selectedDir.trim() : null,
      );
      if (selected != null && selected.trim().isNotEmpty && mounted) {
        setState(() {
          _selectedDir = selected.trim();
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

  Future<void> _finish() async {
    final err = ref.read(storageLocationProvider.notifier).trySet(_selectedDir);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    ref.read(setupCompletedProvider.notifier).complete();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Tk.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Spacer(),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: Tk.primaryGradient,
                  borderRadius: BorderRadius.circular(Tk.rLg),
                ),
                child: const Icon(
                  Icons.headphones_rounded,
                  color: Colors.white,
                  size: 34,
                ),
              ),
              const SizedBox(height: Tk.s24),
              Text('Bem-vindo ao SoundDesk', style: t.headlineMedium),
              const SizedBox(height: Tk.s8),
              Text(
                'Antes de começar, conceda as permissões e escolha a pasta onde suas playlists e músicas serão salvas.',
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: Tk.s24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Tk.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('1. Permissões', style: t.titleSmall),
                      const SizedBox(height: Tk.s8),
                      Row(
                        children: [
                          Icon(
                            _notificationsGranted
                                ? Icons.check_circle_rounded
                                : Icons.notifications_outlined,
                            color: _notificationsGranted
                                ? const Color(0xFF22C55E)
                                : cs.onSurfaceVariant,
                            size: 20,
                          ),
                          const SizedBox(width: Tk.s8),
                          const Expanded(
                            child: Text('Notificações de download em segundo plano'),
                          ),
                        ],
                      ),
                      const SizedBox(height: Tk.s8),
                      Row(
                        children: [
                          Icon(
                            _storageGranted
                                ? Icons.check_circle_rounded
                                : Icons.folder_outlined,
                            color: _storageGranted
                                ? const Color(0xFF22C55E)
                                : cs.onSurfaceVariant,
                            size: 20,
                          ),
                          const SizedBox(width: Tk.s8),
                          const Expanded(
                            child: Text('Acesso ao armazenamento para salvar músicas'),
                          ),
                        ],
                      ),
                      const SizedBox(height: Tk.s12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _requestPermissions,
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('Conceder permissões'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Tk.s16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(Tk.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('2. Pasta das playlists', style: t.titleSmall),
                      const SizedBox(height: Tk.s4),
                      Text(
                        'Cada playlist será salva em uma subpasta própria com o nome dela.',
                        style: t.bodySmall,
                      ),
                      const SizedBox(height: Tk.s8),
                      Text(
                        _selectedDir,
                        style: t.bodySmall?.copyWith(color: cs.primary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: Tk.s12),
                      OutlinedButton.icon(
                        onPressed: _pickFolder,
                        icon: const Icon(Icons.drive_folder_upload_outlined, size: 18),
                        label: const Text('Selecionar pasta'),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: Tk.s12),
                Text(_error!, style: t.bodySmall?.copyWith(color: cs.error)),
              ],
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _finish,
                  child: const Text('Começar a usar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
