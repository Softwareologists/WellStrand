import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/phr_provider_scope.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/brand.dart';
import 'package:phr/core/normalization/unit_preferences.dart';
import 'package:phr/core/widgets/brand_graphics.dart';
import 'package:phr/features/profiles/presentation/onboarding_profile_screen.dart';
import 'package:phr/features/settings/presentation/settings_screen.dart';

void main() {
  testWidgets(
    '${Brand.name} brand marks and all SVG illustrations render in light and dark themes',
    (tester) async {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    const PhrLogo(size: 56),
                    const PhrMark(size: 32),
                    const PhrWordmark(),
                    for (final kind in PhrIllustrationKind.values)
                      PhrIllustration(
                        kind: kind,
                        height: 96,
                        semanticsLabel: kind.name,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byType(SvgPicture),
          findsNWidgets(3 + PhrIllustrationKind.values.length),
        );
        expect(find.text(Brand.name, findRichText: true), findsOneWidget);
      }
    },
  );

  testWidgets(
    '${Brand.name} ColorMapper adapts SVG colors between light and dark',
    (tester) async {
      Future<Color> resolveMappedStroke(ThemeData theme) async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme,
            home: const Scaffold(body: PhrMark(size: 32)),
          ),
        );
        await tester.pumpAndSettle();

        final svgPicture = tester.widget<SvgPicture>(find.byType(SvgPicture));
        final loader = svgPicture.bytesLoader as SvgAssetLoader;
        return loader.colorMapper!.substitute(
          null,
          'path',
          'stroke',
          const Color(0xFF1B4D89),
        );
      }

      final lightStroke = await resolveMappedStroke(AppTheme.light());
      final darkStroke = await resolveMappedStroke(AppTheme.dark());

      expect(lightStroke, const Color(0xFF1B4D89));
      expect(darkStroke, const Color(0xFF8AB8FF));
      expect(darkStroke, isNot(lightStroke));
    },
  );

  testWidgets(
    'OnboardingProfileScreen renders ${Brand.name} hero SVG and welcome copy',
    (tester) async {
      await tester.pumpWidget(
        PhrProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.light(),
            home: const OnboardingProfileScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WELCOME TO WELLSTRAND'), findsOneWidget);
      expect(find.byType(PhrIllustration), findsOneWidget);
      expect(
        find.bySemanticsLabel('${Brand.name} private health vault'),
        findsOneWidget,
      );
      expect(find.textContaining('Priya'), findsNothing);
    },
  );

  testWidgets('SettingsScreen renders ${Brand.name} wordmark footer', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: SettingsScreen(
          profileCount: 1,
          retentionModeAsync: const AsyncValue.data(null),
          unitPreferences: const UnitPreferences(
            defaultSystem: UnitSystem.conventional,
          ),
          onUnitSystemChanged: (_) {},
          onClearUnitOverrides: () {},
          onManageProfiles: () {},
          onOpenCloudBackup: () {},
          onOpenLearnedTemplates: () {},
          onToggleKeepPdfs: (_) {},
          onOpenExport: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Private, local-first health vault'),
      200,
    );

    expect(find.byType(PhrWordmark), findsOneWidget);
    expect(find.text('Private, local-first health vault'), findsOneWidget);
  });
}
