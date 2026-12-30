import 'package:clipflow/app/providers.dart';
import 'package:clipflow/features/settings/data/settings_repository.dart';
import 'package:clipflow/features/settings/domain/app_settings.dart';
import 'package:clipflow/features/settings/presentation/widgets/clipboard_settings_section.dart';
import 'package:clipflow/l10n/app_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('one duplicate picker preserves and updates legacy settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = SettingsRepository(
      await SharedPreferences.getInstance(),
    );
    await repository.save(
      const AppSettings(
        ignoreDuplicates: false,
        duplicateBehavior: DuplicateBehavior.keepPosition,
      ),
    );
    final labels = lookupAppLocalizations(const Locale('en'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsRepositoryProvider.overrideWithValue(repository)],
        child: const CupertinoApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CupertinoPageScaffold(
            child: SingleChildScrollView(child: ClipboardSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final picker = find.text(labels.duplicate_behavior);
    expect(picker, findsOneWidget);
    expect(find.text(labels.ignore_duplicates), findsNothing);
    expect(find.text(labels.create_new), findsOneWidget);

    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.keep_position));
    await tester.pumpAndSettle();

    expect(repository.load().ignoreDuplicates, isTrue);
    expect(repository.load().duplicateBehavior, DuplicateBehavior.keepPosition);
    expect(find.text(labels.keep_position), findsOneWidget);

    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(CupertinoActionSheet),
        matching: find.text(labels.create_new),
      ),
    );
    await tester.pumpAndSettle();

    expect(repository.load().ignoreDuplicates, isFalse);
    expect(repository.load().duplicateBehavior, DuplicateBehavior.createNew);
  });
}
