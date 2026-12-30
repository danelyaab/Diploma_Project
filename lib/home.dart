import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const languages = {'ru': 'Русский', 'en': 'English', 'kk': 'Қазақша'};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(MoveWellHome(store: LocalStore(), preferences: prefs));
}

extension Translation on BuildContext {
  String tr(String ru, String en, String kk) =>
      switch (Localizations.localeOf(this).languageCode) {
        'kk' => kk,
        'en' => en,
        _ => ru,
      };
}

typedef RowData = Map<String, Object?>;

abstract class Store {
  Future<List<RowData>> read();
  Future<void> insert(RowData row);
}

class LocalStore implements Store {
  late final Future<Database> db = openDatabase(
    'movewell_home.db',
    version: 1,
    onCreate: (db, version) => db.execute('''
    CREATE TABLE entries(
      id INTEGER PRIMARY KEY,
      stamp TEXT NOT NULL,
      type TEXT NOT NULL CHECK(length(trim(type))>0),
      minutes INTEGER NOT NULL CHECK(minutes BETWEEN 0 AND 1440),
      steps INTEGER, metres INTEGER, kcal INTEGER,
      water INTEGER NOT NULL DEFAULT 0,
      source TEXT NOT NULL DEFAULT 'Manual'
    )'''),
  );
  @override
  Future<List<RowData>> read() async =>
      (await db).query('entries', orderBy: 'stamp DESC, id DESC');
  @override
  Future<void> insert(RowData row) async {
    await (await db).insert('entries', row);
  }
}

const ink = Color(0xff3b3550),
    purple = Color(0xff7660ad),
    lavender = Color(0xffe6ddf8),
    mint = Color(0xffd6f1e3),
    sky = Color(0xffd9eafb),
    peach = Color(0xffffe2d2),
    butter = Color(0xfffff1c4),
    rose = Color(0xfff9d9e0);
const heavy = TextStyle(fontWeight: FontWeight.w800, color: ink);
const muted = TextStyle(color: Color(0xff655e78), fontSize: 13);
String two(int n) => n.toString().padLeft(2, '0');
String day(DateTime d) => d.toIso8601String().substring(0, 10);

class MoveWellHome extends StatefulWidget {
  final Store store;
  final SharedPreferences? preferences;
  const MoveWellHome({super.key, required this.store, this.preferences});
  @override
  State<MoveWellHome> createState() => _MoveWellHomeState();
}

class _MoveWellHomeState extends State<MoveWellHome> {
  late String code;
  @override
  void initState() {
    super.initState();
    final saved = widget.preferences?.getString('language');
    code = languages.containsKey(saved) ? saved! : 'ru';
  }

  Future<void> change(String value) async {
    setState(() => code = value);
    await widget.preferences?.setString('language', value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'MoveWell',
    locale: Locale(code),
    supportedLocales: const [Locale('ru'), Locale('en'), Locale('kk')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xfff6f2fb),
      colorScheme: ColorScheme.fromSeed(seedColor: purple, primary: purple),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: Dashboard(store: widget.store, onChange: change),
  );
}

class Dashboard extends StatefulWidget {
  final Store store;
  final ValueChanged<String> onChange;
  const Dashboard({super.key, required this.store, required this.onChange});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  List<RowData> rows = [];
  bool busy = true, failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) load();
  }

  Future<void> load([RowData? row]) async {
    if (mounted) {
      setState(() {
        busy = true;
        failed = false;
      });
    }
    try {
      if (row != null) await widget.store.insert(row);
      final fresh = await widget.store.read();
      if (mounted) setState(() => rows = fresh);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add({bool quick = false}) async {
    final entry = await showModalBottomSheet<RowData>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => EntryForm(quick: quick),
    );
    if (entry != null && mounted) await load(entry);
  }

  Widget card(Color c, Widget child) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: c,
      borderRadius: BorderRadius.circular(23),
    ),
    padding: const EdgeInsets.all(16),
    child: child,
  );
  Widget metric(Color c, String title, String value, String hint) => card(
    c,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: muted),
        Text(value, style: heavy.copyWith(fontSize: 24)),
        Text(hint, style: muted),
      ],
    ),
  );
  Widget rings(List<double> fractions) => SizedBox.square(
    dimension: 112,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (var i = 0; i < 3; i++)
          SizedBox.square(
            dimension: 102.0 - 25 * i,
            child: CircularProgressIndicator(
              value: fractions[i].clamp(0.0, 1.0).toDouble(),
              strokeWidth: 8,
              strokeCap: StrokeCap.round,
              backgroundColor: const Color(0xfff6f1fd),
              color: const [
                Color(0xff8e7cc3),
                Color(0xff4da683),
                Color(0xffed9265),
              ][i],
            ),
          ),
        const Icon(Icons.directions_walk_rounded, size: 25, color: ink),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final all = rows.where((r) => (r['water'] as int? ?? 0) == 0).toList();
    final today = rows
        .where((r) => r['stamp'].toString().startsWith(day(now)))
        .toList();
    final workouts = today.where((r) => (r['minutes'] as int) > 0).toList();
    int? total(String key) {
      final values = today.map((r) => r[key]).whereType<int>();
      return values.isEmpty ? null : values.reduce((a, b) => a + b);
    }

    final steps = total('steps'),
        metres = total('metres'),
        cal = total('kcal'),
        water = total('water') ?? 0;
    final mins = workouts.isEmpty ? null : total('minutes');
    final minutes = context.tr('мин', 'min', 'мин');
    final manual = context.tr('Вручную', 'Manual', 'Қолмен');
    final date = MaterialLocalizations.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    return Scaffold(
      floatingActionButton: busy || failed
          ? null
          : FloatingActionButton(
        key: const Key('add'),
        tooltip: context.tr(
          'Добавить активность',
          'Add activity',
          'Белсенділік қосу',
        ),
        onPressed: () => add(),
        backgroundColor: purple,
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: failed
                ? Center(
              child: TextButton(
                onPressed: () => load(),
                child: Text(
                  context.tr(
                    'Ошибка базы. Загрузить снова',
                    'Database error. Try again',
                    'Дерекқор қатесі. Қайталау',
                  ),
                ),
              ),
            )
                : busy
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 90),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          date.formatFullDate(now),
                          style: muted,
                        ),
                      ),
                      PopupMenuButton<String>(
                        key: const Key('language'),
                        tooltip: context.tr('Язык', 'Language', 'Тіл'),
                        initialValue: locale,
                        onSelected: widget.onChange,
                        itemBuilder: (_) => [
                          for (final e in languages.entries)
                            PopupMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              const Icon(Icons.language, color: purple),
                              const SizedBox(width: 5),
                              Text(locale.toUpperCase(), style: heavy),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    context.tr(
                      'Привет, Алия 👋',
                      'Hello, Aliya 👋',
                      'Сәлем, Әлия 👋',
                    ),
                    style: heavy.copyWith(fontSize: 26),
                  ),
                  const SizedBox(height: 16),
                  card(
                    lavender,
                    Row(
                      children: [
                        rings([
                          (steps ?? 0) / 8000,
                          (mins ?? 0) / 45,
                          workouts.length / 2,
                        ]),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${steps ?? "—"} / 8 000 ${context.tr('шагов', 'steps', 'қадам')}',
                                style: heavy,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${mins ?? "—"} / 45 $minutes',
                                style: heavy,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${workouts.length} / 2 ${context.tr('тренировки', 'workouts', 'жаттығу')}',
                                style: heavy,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                context.tr(
                                  '— нет данных',
                                  '— no data',
                                  '— дерек жоқ',
                                ),
                                style: muted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: metric(
                          sky,
                          context.tr('Пройдено', 'Distance', 'Қашықтық'),
                          metres == null
                              ? '— ${context.tr('км', 'km', 'км')}'
                              : '${(metres / 1000).toStringAsFixed(2)} ${context.tr('км', 'km', 'км')}',
                          context.tr('вручную', 'manual', 'қолмен'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: metric(
                          peach,
                          context.tr('Калории', 'Calories', 'Калория'),
                          cal?.toString() ?? '—',
                          context.tr(
                            'оценка вручную',
                            'manual estimate',
                            'қолмен есептелген',
                          ),
                        ),
                      ),
                    ],
                  ),
                  card(
                    mint,
                    Row(
                      children: [
                        const Icon(Icons.timer_outlined, color: ink),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr(
                                  'У меня есть 10 минут',
                                  'I have 10 minutes',
                                  'Менде 10 минут бар',
                                ),
                                style: heavy,
                              ),
                              Text(
                                context.tr(
                                  'Идея для занятия',
                                  'Activity idea',
                                  'Жаттығу ұсынысы',
                                ),
                                style: muted,
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: () => add(quick: true),
                          child: Text(
                            context.tr('Найти', 'Find', 'Табу'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  card(
                    butter,
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.tr(
                                  'Задание на сегодня',
                                  'Today’s task',
                                  'Бүгінгі тапсырма',
                                ),
                                style: muted,
                              ),
                              Text(
                                context.tr(
                                  'Вода: $water из 6 стаканов',
                                  'Water: $water of 6 glasses',
                                  'Су: $water / 6 стақан',
                                ),
                                style: heavy,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr(
                            'Добавить стакан',
                            'Add a glass',
                            'Бір стақан қосу',
                          ),
                          onPressed: () => load({
                            'type': 'Вода',
                            'water': 1,
                            'minutes': 0,
                            'stamp': DateTime.now().toIso8601String(),
                          }),
                          icon: const Icon(
                            Icons.add_circle_outline,
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  card(
                    Colors.white,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr(
                            'Последняя тренировка',
                            'Last workout',
                            'Соңғы жаттығу',
                          ),
                          style: muted,
                        ),
                        const SizedBox(height: 6),
                        if (all.isEmpty)
                          Text(
                            context.tr(
                              'Нет данных',
                              'No data',
                              'Дерек жоқ',
                            ),
                            style: heavy,
                          )
                        else ...[
                          Text(
                            "${all.first['type']}, ${all.first['minutes']} $minutes",
                            style: heavy,
                          ),
                          Text(
                            "${formatStamp(all.first, date)} · $manual",
                            style: muted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  card(
                    rose,
                    Row(
                      children: [
                        Icon(Icons.watch_outlined, color: ink),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            context.tr(
                              'Часы Huawei · не подключены',
                              'Huawei watch · not connected',
                              'Huawei сағаты · қосылмаған',
                            ),
                            style: heavy,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ExpansionTile(
                    title: Text(
                      context.tr(
                        'Последние 7 дней',
                        'Last 7 days',
                        'Соңғы 7 күн',
                      ),
                      style: heavy,
                    ),
                    children: [
                      for (int i = 0; i < 7; i++)
                        history(
                          DateTime(now.year, now.month, now.day - i),
                          all,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String formatStamp(RowData row, MaterialLocalizations date) {
    final d = DateTime.parse(row['stamp'] as String);
    return '${date.formatShortDate(d)} ${date.formatTimeOfDay(TimeOfDay.fromDateTime(d))}';
  }

  Widget history(DateTime d, List<RowData> all) {
    final minutes = context.tr('мин', 'min', 'мин');
    final manual = context.tr('Вручную', 'Manual', 'Қолмен');
    final items = all.where((r) => r['stamp'].toString().startsWith(day(d)));
    return ListTile(
      title: Text(MaterialLocalizations.of(context).formatShortDate(d)),
      subtitle: Text(
        items.isEmpty
            ? context.tr('Нет данных', 'No data', 'Дерек жоқ')
            : items
            .map(
              (r) => "${r['type']} · ${r['minutes']} $minutes · $manual",
        )
            .join('\n'),
      ),
    );
  }
}

class EntryForm extends StatefulWidget {
  final bool quick;
  const EntryForm({super.key, required this.quick});
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  bool submitted = false;
  Widget field(String key, String label, {String start = '', int? max}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: Key(key),
          initialValue: start,
          decoration: InputDecoration(labelText: label),
          keyboardType: max == null
              ? TextInputType.text
              : const TextInputType.numberWithOptions(signed: true),
          onSaved: (s) => values[key] = s!.trim(),
          validator: (text) {
            final value = text!.trim();
            if (max == null) {
              return value.isEmpty || value.length > 60
                  ? context.tr(
                'Укажите занятие (1–60 символов)',
                'Enter an activity (1–60 characters)',
                'Жаттығу атауын енгізіңіз (1–60 таңба)',
              )
                  : null;
            }
            final low = key == 'minutes' ? 1 : 0;
            if (low == 0 && value.isEmpty) return null;
            final n = int.tryParse(value);
            return n == null || n < low || n > max
                ? context.tr(
              'Введите целое число от $low до $max',
              'Enter a whole number from $low to $max',
              '$low мен $max аралығындағы бүтін санды енгізіңіз',
            )
                : null;
          },
        ),
      );
  void save() {
    if (submitted || !form.currentState!.validate()) return;
    submitted = true;
    form.currentState!.save();
    Navigator.pop(context, <String, Object?>{
      'type': values['type'],
      'minutes': int.parse(values['minutes']!),
      'stamp': DateTime.now().toIso8601String(),
      'source': 'Manual',
      'water': 0,
      for (final k in ['steps', 'metres', 'kcal']) k: int.tryParse(values[k]!),
    });
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.quick
                ? context.tr(
              'Идея: короткая прогулка',
              'Idea: a short walk',
              'Ұсыныс: қысқа серуен',
            )
                : context.tr(
              'Новая активность',
              'New activity',
              'Жаңа белсенділік',
            ),
            style: heavy.copyWith(fontSize: 21),
          ),
          Text(
            context.tr(
              'Запись на сегодня · время сохранения',
              'Today · time recorded on save',
              'Бүгін · сақталған уақыт',
            ),
            style: muted,
          ),
          const SizedBox(height: 16),
          field(
            'type',
            context.tr('Занятие', 'Activity', 'Жаттығу'),
            start: widget.quick
                ? context.tr('Прогулка', 'Walk', 'Серуен')
                : context.tr('Ходьба', 'Walking', 'Жаяу жүру'),
          ),
          field(
            'minutes',
            context.tr('Минуты', 'Minutes', 'Минут'),
            start: widget.quick ? '10' : '30',
            max: 1440,
          ),
          field(
            'steps',
            context.tr(
              'Шаги · необязательно',
              'Steps · optional',
              'Қадам саны · міндетті емес',
            ),
            max: 999999,
          ),
          field(
            'metres',
            context.tr(
              'Метры · необязательно',
              'Metres · optional',
              'Метр · міндетті емес',
            ),
            max: 999999,
          ),
          field(
            'kcal',
            context.tr(
              'Калории · необязательно',
              'Calories · optional',
              'Калория · міндетті емес',
            ),
            max: 99999,
          ),
          FilledButton(
            key: const Key('save'),
            onPressed: save,
            child: Text(context.tr('Сохранить', 'Save', 'Сақтау')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Отмена', 'Cancel', 'Бас тарту')),
          ),
        ],
      ),
    ),
  );
}
