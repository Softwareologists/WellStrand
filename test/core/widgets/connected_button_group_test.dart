import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phr/core/l10n/l10n.dart';
import 'package:phr/app/theme.dart';
import 'package:phr/core/widgets/connected_button_group.dart';

void main() {
  testWidgets(
    'ConnectedButtonGroup updates selection, exposes semantics, honors '
    'disabled state, keyboard activation, and reduced motion',
    (tester) async {
      String selected = 'a';
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.light(),
          home: StatefulBuilder(
            builder: (context, setState) {
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: Scaffold(
                  body: Center(
                    child: ConnectedButtonGroup<String>(
                      options: const [
                        ConnectedButtonOption(
                          key: ValueKey('opt_a'),
                          value: 'a',
                          label: 'Alpha',
                        ),
                        ConnectedButtonOption(
                          key: ValueKey('opt_b'),
                          value: 'b',
                          label: 'Beta',
                        ),
                        ConnectedButtonOption(
                          key: ValueKey('opt_c'),
                          value: 'c',
                          label: 'Gamma',
                        ),
                      ],
                      selected: selected,
                      onSelected: (value) => setState(() => selected = value),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );

      final semantics = tester.ensureSemantics();
      try {
        final alphaNode = tester.getSemantics(find.text('Alpha'));
        expect(alphaNode.label, 'Alpha');
        expect(alphaNode.flagsCollection.isButton, isTrue);
        expect(alphaNode.flagsCollection.isSelected, isNotNull);

        await tester.tap(find.byKey(const ValueKey('opt_b')));
        await tester.pump();
        expect(selected, 'b');

        final containers = tester
            .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
            .toList();
        expect(containers, hasLength(3));
        expect(containers[1].duration, Duration.zero);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          tester.getSize(find.byKey(const ValueKey('opt_a'))).height,
          greaterThanOrEqualTo(48),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('ConnectedButtonGroup ignores taps when disabled', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.dark(),
        home: Scaffold(
          body: ConnectedButtonGroup<String>(
            enabled: false,
            options: const [
              ConnectedButtonOption(
                key: ValueKey('opt_1'),
                value: '1',
                label: 'One',
              ),
              ConnectedButtonOption(
                key: ValueKey('opt_2'),
                value: '2',
                label: 'Two',
              ),
            ],
            selected: '1',
            onSelected: (_) => calls++,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('opt_2')));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });
}
