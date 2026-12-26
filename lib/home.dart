import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

void main() => runApp(MoveWellHome(store: LocalStore()));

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

class MoveWellHome extends StatelessWidget {
  final Store store;
  const MoveWellHome({super.key, required this.store});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xfff6f2fb),
      colorScheme: ColorScheme.fromSeed(seedColor: purple, primary: purple),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: Dashboard(store: store),
  );
}

class Dashboard extends StatefulWidget {
  final Store store;
  const Dashboard({super.key, required this.store});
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
    if (mounted)
      setState(() {
        busy = true;
        failed = false;
      });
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
    const weekdays = [
      'Понедельник',
      'Вторник',
      'Среда',
      'Четверг',
      'Пятница',
      'Суббота',
      'Воскресенье',
    ];
    const months = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return Scaffold(
      floatingActionButton: busy || failed
          ? null
          : FloatingActionButton(
              key: const Key('add'),
              tooltip: 'Добавить активность',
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
                      child: const Text('Ошибка базы. Загрузить снова'),
                    ),
                  )
                : busy
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 90),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${weekdays[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}',
                          style: muted,
                        ),
                        Text(
                          'Привет, Алия 👋',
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
                                      '${steps ?? "—"} / 8 000 шагов',
                                      style: heavy,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '${mins ?? "—"} / 45 мин',
                                      style: heavy,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      '${workouts.length} / 2 тренировки',
                                      style: heavy,
                                    ),
                                    const SizedBox(height: 6),
                                    const Text('— нет данных', style: muted),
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
                                'Пройдено',
                                metres == null
                                    ? '— км'
                                    : '${(metres / 1000).toStringAsFixed(2)} км',
                                'вручную',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: metric(
                                peach,
                                'Калории',
                                cal?.toString() ?? '—',
                                'оценка вручную',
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
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('У меня есть 10 минут', style: heavy),
                                    Text('Идея для занятия', style: muted),
                                  ],
                                ),
                              ),
                              FilledButton(
                                onPressed: () => add(quick: true),
                                child: const Text('Найти'),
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
                                    const Text(
                                      'Задание на сегодня',
                                      style: muted,
                                    ),
                                    Text(
                                      'Вода: $water из 6 стаканов',
                                      style: heavy,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Добавить стакан',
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
                              const Text('Последняя тренировка', style: muted),
                              const SizedBox(height: 6),
                              if (all.isEmpty)
                                const Text('Нет данных', style: heavy)
                              else ...[
                                Text(
                                  "${all.first['type']}, ${all.first['minutes']} мин",
                                  style: heavy,
                                ),
                                Text(
                                  "${all.first['stamp'].toString().substring(0, 16).replaceFirst('T', ' ')} · Вручную (Manual)",
                                  style: muted,
                                ),
                              ],
                            ],
                          ),
                        ),
                        card(
                          rose,
                          const Row(
                            children: [
                              Icon(Icons.watch_outlined, color: ink),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Часы Huawei · не подключены',
                                  style: heavy,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ExpansionTile(
                          title: const Text('Последние 7 дней', style: heavy),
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

  Widget history(DateTime d, List<RowData> all) {
    final items = all.where((r) => r['stamp'].toString().startsWith(day(d)));
    return ListTile(
      title: Text('${two(d.day)}.${two(d.month)}'),
      subtitle: Text(
        items.isEmpty
            ? 'Нет данных'
            : items
                  .map((r) => "${r['type']} · ${r['minutes']} мин · Manual")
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
            if (max == null)
              return value.isEmpty || value.length > 60
                  ? 'Укажите занятие (1–60 символов)'
                  : null;
            final low = key == 'minutes' ? 1 : 0;
            if (low == 0 && value.isEmpty) return null;
            final n = int.tryParse(value);
            return n == null || n < low || n > max
                ? 'Введите целое число от $low до $max'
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
            widget.quick ? 'Идея: короткая прогулка' : 'Новая активность',
            style: heavy.copyWith(fontSize: 21),
          ),
          const Text('Запись на сегодня · время сохранения', style: muted),
          const SizedBox(height: 16),
          field('type', 'Занятие', start: widget.quick ? 'Прогулка' : 'Ходьба'),
          field(
            'minutes',
            'Минуты',
            start: widget.quick ? '10' : '30',
            max: 1440,
          ),
          field('steps', 'Шаги · необязательно', max: 999999),
          field('metres', 'Метры · необязательно', max: 999999),
          field('kcal', 'Калории · необязательно', max: 99999),
          FilledButton(
            key: const Key('save'),
            onPressed: save,
            child: const Text('Сохранить'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
        ],
      ),
    ),
  );
}
