import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacus_flutter/theme.dart';
import 'package:pacus_flutter/ui/pacus_theme_menu.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x >= y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  test('both themes have readable foregrounds and rounded cards', () {
    for (final theme in [PacusTheme.light(), PacusTheme.dark()]) {
      final s = theme.colorScheme;
      for (final pair in [
        (s.primary, s.onPrimary),
        (s.primaryContainer, s.onPrimaryContainer),
        (s.secondary, s.onSecondary),
        (s.secondaryContainer, s.onSecondaryContainer),
        (s.tertiary, s.onTertiary),
        (s.tertiaryContainer, s.onTertiaryContainer),
        (s.error, s.onError),
        (s.surface, s.onSurface),
        (s.surfaceContainerLow, s.onSurfaceVariant),
      ]) {
        expect(contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
      }
      expect(theme.textTheme.bodyMedium?.fontFamily, 'Nunito');
      final shape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(26));
    }
  });
  for (final width in [360.0, 768.0, 1200.0]) {
    for (final dark in [false, true]) {
      testWidgets('appearance menu renders at $width, dark=$dark', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        ThemeMode? selected;
        await tester.pumpWidget(MaterialApp(
          theme: dark ? PacusTheme.dark() : PacusTheme.light(),
          home: Scaffold(body: Align(
            alignment: Alignment.topRight,
            child: PacusThemeMenu(
              themeMode: ThemeMode.system,
              onChanged: (value) => selected = value,
              compact: width < 900,
            ),
          )),
        ));
        await tester.tap(find.byTooltip('Aparência'));
        await tester.pumpAndSettle();
        expect(find.text('Modo diurno'), findsOneWidget);
        expect(find.text('Modo noturno'), findsOneWidget);
        expect(find.text('Seguir dispositivo'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Modo noturno'));
        await tester.pumpAndSettle();
        expect(selected, ThemeMode.dark);
        expect(tester.takeException(), isNull);
      });
    }
  }

}
