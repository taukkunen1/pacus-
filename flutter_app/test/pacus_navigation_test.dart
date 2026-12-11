import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacus_flutter/theme.dart';
import 'package:pacus_flutter/ui/pacus_navigation.dart';

void main() {
  const items = [
    PacusNavItem('Hoje', Icons.today_outlined),
    PacusNavItem('Chat', Icons.chat_bubble_outline, badge: 2),
    PacusNavItem('Histórico', Icons.history),
    PacusNavItem('Pontos e Loja', Icons.stars_outlined),
    PacusNavItem('PACUS', Icons.water),
    PacusNavItem('Atividade', Icons.receipt_long_outlined),
    PacusNavItem('Configurações', Icons.settings_outlined),
  ];

  for (final size in [const Size(320, 640), const Size(768, 900),
      const Size(1200, 800), const Size(1000, 420)]) {
    for (final dark in [false, true]) {
      testWidgets('navigation reaches every destination at $size dark=$dark', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var index = 0;
        await tester.pumpWidget(MaterialApp(
          theme: dark ? PacusTheme.dark() : PacusTheme.light(),
          home: StatefulBuilder(builder: (context, setState) => PacusNavigation(
            items: items, index: index, onSelected: (value) => setState(() => index = value),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            onThemeChanged: (_) {},
            body: Center(child: Text('Screen $index')),
          )),
        ));
        await tester.pumpAndSettle();
        if (size.width >= 900 && size.height >= 680) {
          for (var i = 0; i < items.length; i++) {
            await tester.tap(find.text(items[i].label));
            await tester.pumpAndSettle();
            expect(find.text('Screen $i'), findsOneWidget);
          }
        } else {
          for (final i in [0, 1, 3]) {
            await tester.tap(find.byKey(ValueKey('nav-${items[i].label}')));
            await tester.pumpAndSettle();
            expect(find.text('Screen $i'), findsOneWidget);
          }
          for (final i in [2, 4, 5, 6]) {
            await tester.tap(find.byKey(const ValueKey('nav-more')));
            await tester.pumpAndSettle();
            final tile = find.byKey(ValueKey('nav-more-${items[i].label}'));
            await tester.ensureVisible(tile);
            await tester.tap(tile);
            await tester.pumpAndSettle();
            expect(find.text('Screen $i'), findsOneWidget);
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
