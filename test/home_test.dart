import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diploma_project/home.dart';

class TestStore implements Store {
  final data = <RowData>[];
  @override
  Future<List<RowData>> read() async => List.of(data);
  @override
  Future<void> insert(RowData row) async {
    data.insert(0, row);
  }
}

void main() {
  late TestStore store;
  setUp(() {
    store = TestStore();
  });
  Future<void> launch(WidgetTester t) async {
    await t.pumpWidget(MoveWellHome(store: store));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder key(String s) => find.byKey(Key(s));
  testWidgets('Empty day shows unavailable values', (t) async {
    await launch(t);
    expect(find.text('— / 8 000 шагов'), findsOneWidget);
    expect(find.text('— / 45 мин'), findsOneWidget);
    expect(find.text('Нет данных'), findsOneWidget);
  });
  testWidgets(
    'AT-03: manual walk appears once and survives widget recreation',
        (t) async {
      await launch(t);
      await tap(t, key('add'));
      await tap(t, key('save'));
      expect(store.data.length, 1);
      expect(store.data.first['source'], 'Manual');
      expect(find.text('30 / 45 мин'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await launch(t);
      expect(find.text('Ходьба, 30 мин'), findsOneWidget);
      expect(find.textContaining('Вручную'), findsOneWidget);
    },
  );
  for (final invalid in ['0', '-1', '', '1.5', '1441']) {
    testWidgets('AT-03: reject duration "$invalid"', (t) async {
      await launch(t);
      await tap(t, key('add'));
      await t.enterText(key('minutes'), invalid);
      await tap(t, key('save'));
      expect(store.data, isEmpty);
      expect(find.text('Введите целое число от 1 до 1440'), findsOneWidget);
    });
  }
  testWidgets('AT-03: reject blank type', (t) async {
    await launch(t);
    await tap(t, key('add'));
    await t.enterText(key('type'), ' ');
    await tap(t, key('save'));
    expect(store.data, isEmpty);
    expect(find.textContaining('Укажите занятие'), findsOneWidget);
  });
  testWidgets('Measured zero stays zero', (t) async {
    await launch(t);
    await tap(t, key('add'));
    await t.enterText(key('steps'), '0');
    await tap(t, key('save'));
    expect(find.text('0 / 8 000 шагов'), findsOneWidget);
  });
  testWidgets('Water does not count as a workout', (t) async {
    await launch(t);
    await tap(t, find.byTooltip('Добавить стакан'));
    expect(find.text('Вода: 1 из 6 стаканов'), findsOneWidget);
    expect(find.text('— / 45 мин'), findsOneWidget);
    expect(find.text('0 / 2 тренировки'), findsOneWidget);
  });
  testWidgets('Suggestion requires confirmation', (t) async {
    await launch(t);
    await tap(t, find.text('Найти'));
    expect(store.data, isEmpty);
    await tap(t, key('save'));
    expect(find.text('Прогулка, 10 мин'), findsOneWidget);
  });
  testWidgets('Seven days exclude yesterday from today', (t) async {
    final n = DateTime.now();
    store.data.add({
      'stamp': DateTime(n.year, n.month, n.day - 1).toIso8601String(),
      'type': 'Бег',
      'minutes': 15,
    });
    await launch(t);
    expect(find.text('— / 45 мин'), findsOneWidget);
    await tap(t, find.text('Последние 7 дней'));
    expect(find.text('Бег · 15 мин · Вручную'), findsOneWidget);
    expect(find.text('Нет данных'), findsNWidgets(6));
  });
  testWidgets('Narrow phone layout', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await launch(t);
    expect(t.takeException(), isNull);
  });
}
