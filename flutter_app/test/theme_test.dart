import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacus_flutter/theme.dart';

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
}
