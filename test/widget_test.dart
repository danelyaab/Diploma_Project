import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:diploma_project/home.dart';
import 'home_test.dart' show TestStore;

void main() {
  for (final lang in ['en', 'kk', 'ru']) {
    testWidgets('MoveWell – $lang dashboard, form and saved language', (
        t,
        ) async {
      SharedPreferences.setMockInitialValues({
        'language': lang == 'ru' ? 'en' : 'ru',
      });
      final prefs = await SharedPreferences.getInstance();
      final store = TestStore();
      final i = ['en', 'kk', 'ru'].indexOf(lang);
      Future<void> launch() async {
        await t.pumpWidget(MoveWellHome(store: store, preferences: prefs));
        await t.pumpAndSettle();
      }

      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await launch();
      await tap(find.byKey(const Key('language')));
      await tap(find.text(languages[lang]!));
      expect(prefs.getString('language'), lang);
      expect(
        find.text(['Hello, Aliya 👋', 'Сәлем, Әлия 👋', 'Привет, Алия 👋'][i]),
        findsOneWidget,
      );
      await tap(find.byKey(const Key('add')));
      expect(
        find.text(['New activity', 'Жаңа белсенділік', 'Новая активность'][i]),
        findsOneWidget,
      );
      await t.enterText(find.byKey(const Key('minutes')), '0');
      await tap(find.byKey(const Key('save')));
      expect(find.textContaining('1440'), findsOneWidget);
      await t.enterText(find.byKey(const Key('minutes')), '30');
      await t.enterText(find.byKey(const Key('type')), 'Yoga');
      await tap(find.byKey(const Key('save')));
      expect(store.data.single['type'], 'Yoga');
      await t.pumpWidget(const SizedBox());
      await launch();
      expect(find.text(lang.toUpperCase()), findsOneWidget);
      expect(find.textContaining('Yoga, 30'), findsOneWidget);
      await tap(find.text(['Find', 'Табу', 'Найти'][i]));
      expect(
        find.text(
          [
            'Idea: a short walk',
            'Ұсыныс: қысқа серуен',
            'Идея: короткая прогулка',
          ][i],
        ),
        findsOneWidget,
      );
      await tap(find.text(['Cancel', 'Бас тарту', 'Отмена'][i]));
      expect(store.data.length, 1);
    });
  }
}
