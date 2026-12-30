import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clipflow/l10n/app_localizations.dart';
import 'providers.dart';
import 'theme/app_theme.dart';
import '../features/touch_notch/presentation/touch_notch_overlay.dart';


class TouchNotchWindowApp extends ConsumerWidget {
  const TouchNotchWindowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final theme = AppTheme.theme(
      settings.themeMode,
      accentKey: settings.accentColor,
    );

    return CupertinoApp(
      locale: Locale(settings.language),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      title: 'Touch Note',
      debugShowCheckedModeBanner: false,
      theme: theme.copyWith(
        scaffoldBackgroundColor: const Color(0x00000000),
        barBackgroundColor: const Color(0x00000000),
      ),
      home: const CupertinoPageScaffold(
        backgroundColor: Color(0x00000000),
        child: TouchNotchOverlay(isEmbedded: false),
      ),
    );
  }
}
