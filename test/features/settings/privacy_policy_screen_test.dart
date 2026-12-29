import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/features/settings/presentation/privacy_policy_screen.dart';

void main() {
  testWidgets('PrivacyPolicyScreen loads and renders bundled PRIVACY.md', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        home: const PrivacyPolicyScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('WellStrand privacy policy'), findsOneWidget);
    expect(find.text('Health Connect'), findsOneWidget);
  });
}
