import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pacus_flutter/models.dart';
import 'package:pacus_flutter/screens/personal_routine.dart';

void main() {
  const tasks = [
    DailyTask(id: 'a', title: 'Guardar carros', period: 'Morning',
        type: 'Simple', status: 'Pending', points: 5),
    DailyTask(id: 'b', title: 'Ler livro', period: 'Morning',
        type: 'Simple', status: 'Pending', points: 0),
  ];

  testWidgets('reorders and checks without changing shared tasks', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PersonalRoutine(tasks: tasks)));
    await tester.tap(find.byTooltip('Descer').first);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Ler livro')).dy,
        lessThan(tester.getTopLeft(find.text('Guardar carros')).dy));
    await tester.tap(find.text('Ler livro'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Você marcou'), findsOneWidget);
    expect(tasks.first.id, 'a');
    expect(tasks.last.isDone, isFalse);
  });

  testWidgets('shows only chosen answers in the family view', (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: PersonalRoutine(tasks: tasks)));
    await tester.tap(find.text('Diário de bordo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Mostrar isto');
    await tester.enterText(find.byType(TextFormField).at(1), 'Só para mim');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mostrar esta resposta').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mostrar à família'));
    await tester.pumpAndSettle();
    expect(find.text('Mostrar isto'), findsOneWidget);
    expect(find.text('Só para mim'), findsNothing);
  });
}
