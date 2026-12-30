import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/database/app_database.dart';
import 'features/settings/data/settings_repository.dart';
import 'features/touch_notch/data/touch_notch_providers.dart';
import 'features/touch_notch/data/touch_notch_service.dart';

import 'app/touch_notch_window_app.dart';

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();

  final isTouchNotchWindow = args.contains('--touch-notch-window');
  final isDesktop = Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  if (isDesktop && !isTouchNotchWindow) {
    await windowManager.ensureInitialized();
    await hotKeyManager.unregisterAll();
    const options = WindowOptions(
      size: Size(1180, 760),
      minimumSize: Size(820, 560),
      center: true,
      title: 'ClipFlow',
      titleBarStyle: TitleBarStyle.hidden,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  final database = await AppDatabase.open();
  final preferences = await SharedPreferences.getInstance();
  final settingsRepository = SettingsRepository(preferences);
  final touchNotchService = TouchNotchService(preferences);

  if (isTouchNotchWindow) {
    runApp(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          settingsRepositoryProvider.overrideWithValue(settingsRepository),
          touchNotchServiceProvider.overrideWithValue(touchNotchService),
        ],
        child: const TouchNotchWindowApp(),
      ),
    );
    return;
  }

  runApp(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        settingsRepositoryProvider.overrideWithValue(settingsRepository),
        touchNotchServiceProvider.overrideWithValue(touchNotchService),
      ],
      child: const ClipFlowApp(),
    ),
  );
}

