import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/setup/setup_screen.dart';
import 'shared/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const SoundDeskApp(),
    ),
  );
}

class SoundDeskApp extends ConsumerWidget {
  const SoundDeskApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setupDone = ref.watch(setupCompletedProvider);
    final themeMode = ref.watch(themeModeProvider);
    if (!setupDone) {
      return MaterialApp(
        title: 'SoundDesk',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: const SetupScreen(),
      );
    }
    return MaterialApp.router(
      title: 'SoundDesk',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: appRouter,
    );
  }
}
