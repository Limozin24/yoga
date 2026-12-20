import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:home_widget/home_widget.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// ───────────────────────── Позы и проверка по углам ─────────────────────────

class Check {
  final String joint, mode, hint; // mode: 'both' (обе стороны) | 'any' (хотя бы одна)
  final double min, max;
  const Check(this.joint, this.min, this.max, this.mode, this.hint);
}

class YogaPose {
  final String id, name, desc;
  final int level;
  final List<Check> checks;
  const YogaPose(this.id, this.name, this.level, this.desc, this.checks);
}

const poses = <YogaPose>[
  YogaPose('mountain', 'Гора', 1,
      'Встань прямо, стопы вместе, руки вдоль тела. Вытянись макушкой вверх. Снимай спереди.', [
    Check('knee', 165, 180, 'both', 'Выпрями колени'),
    Check('hip', 165, 180, 'both', 'Встань ровно, не наклоняйся вперёд'),
  ]),
  YogaPose('chair', 'Стул', 1,
      'Согни колени, будто садишься на стул, руки подними вверх. Снимай спереди.', [
    Check('knee', 80, 145, 'both', 'Присядь глубже, будто садишься на стул'),
    Check('arm', 130, 180, 'both', 'Подними руки вверх, к ушам'),
  ]),
  YogaPose('tree', 'Дерево', 1,
      'Стоя на одной ноге, стопу второй поставь на бедро или голень, колено в сторону. Снимай спереди.', [
    Check('knee', 165, 180, 'any', 'Опорная нога должна быть прямой'),
    Check('knee', 20, 100, 'any', 'Подтяни стопу к бедру, колено разверни в сторону'),
  ]),
  YogaPose('fold', 'Наклон вперёд', 1,
      'Ноги прямые, наклонись от бёдер, ладони к полу или голеням. Снимай сбоку.', [
    Check('hip', 15, 80, 'any', 'Наклонись глубже, складываясь от бёдер'),
    Check('knee', 160, 180, 'any', 'Не сгибай колени'),
  ]),
  YogaPose('warrior1', 'Воин I', 2,
      'Выпад: передняя нога согнута, задняя прямая, руки вверх. Снимай сбоку.', [
    Check('knee', 70, 120, 'any', 'Согни переднюю ногу примерно до 90°'),
    Check('knee', 160, 180, 'any', 'Задняя нога прямая'),
    Check('arm', 140, 180, 'both', 'Подними руки вверх'),
  ]),
  YogaPose('warrior2', 'Воин II', 2,
      'Широкий выпад, передняя нога на 90°, руки в стороны на уровне плеч. Снимай спереди.', [
    Check('knee', 70, 120, 'any', 'Согни переднюю ногу примерно до 90°'),
    Check('knee', 160, 180, 'any', 'Задняя нога прямая'),
    Check('elbow', 155, 180, 'both', 'Руки прямые'),
    Check('arm', 70, 115, 'both', 'Руки на уровне плеч, параллельно полу'),
  ]),
  YogaPose('plank', 'Планка', 2,
      'Упор лёжа на прямых руках, тело в одну линию от головы до пяток. Снимай строго сбоку.', [
    Check('elbow', 150, 180, 'any', 'Выпрями руки'),
    Check('body', 155, 180, 'any', 'Держи тело в одну линию: таз не провисает и не торчит вверх'),
  ]),
  YogaPose('dog', 'Собака мордой вниз', 2,
      'Таз вверх, тело как перевёрнутая буква V, руки и ноги прямые. Снимай сбоку.', [
    Check('hip', 55, 115, 'any', 'Подними таз выше, тело как перевёрнутая V'),
    Check('knee', 155, 180, 'any', 'Выпрями ноги'),
    Check('elbow', 155, 180, 'any', 'Выпрями руки'),
  ]),
];

const _joints = {
  'knee': ['hip', 'knee', 'ankle'],
  'elbow': ['shoulder', 'elbow', 'wrist'],
  'hip': ['shoulder', 'hip', 'knee'],
  'body': ['shoulder', 'hip', 'ankle'],
  'arm': ['hip', 'shoulder', 'elbow'],
};

double _angle(PoseLandmark a, PoseLandmark b, PoseLandmark c) {
  final v1x = a.x - b.x, v1y = a.y - b.y, v2x = c.x - b.x, v2y = c.y - b.y;
  final m = sqrt(v1x * v1x + v1y * v1y) * sqrt(v2x * v2x + v2y * v2y);
  if (m == 0) return 0;
  return acos(((v1x * v2x + v1y * v2y) / m).clamp(-1.0, 1.0)) * 180 / pi;
}

double? _sideAngle(Map<PoseLandmarkType, PoseLandmark> lms, String side, String joint) {
  final pts = _joints[joint]!
      .map((n) => lms[PoseLandmarkType.values.byName('$side${n[0].toUpperCase()}${n.substring(1)}')])
      .toList();
  if (pts.any((p) => p == null || p.likelihood < 0.4)) return null;
  return _angle(pts[0]!, pts[1]!, pts[2]!);
}

(bool, String) evaluate(YogaPose pose, Map<PoseLandmarkType, PoseLandmark> lms) {
  final bad = <String>[];
  var unseen = false;
  for (final c in pose.checks) {
    final seen = ['left', 'right'].map((s) => _sideAngle(lms, s, c.joint)).whereType<double>().toList();
    if (seen.isEmpty || (c.mode == 'both' && seen.length < 2)) {
      unseen = true;
      continue;
    }
    bool inRange(double v) => v >= c.min && v <= c.max;
    final ok = c.mode == 'both' ? seen.every(inRange) : seen.any(inRange);
    if (!ok) bad.add(c.hint);
  }
  if (bad.isNotEmpty) {
    final t = bad.toSet().map((h) => '• $h').join('\n');
    return (false, unseen ? '$t\n• Часть тела не видно, отойди дальше' : t);
  }
  if (unseen) return (false, 'Не вижу тело целиком. Отойди на 2-3 метра, чтобы влезть в кадр с головы до ног, и включи свет.');
  return (true, 'Поза засчитана! 🔥');
}

// ───────────────────────── Данные и серия ─────────────────────────

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

List<YogaPose> posesFor(DateTime day, int level, int minutes) {
  final pool = poses.where((p) => p.level <= level).toList();
  pool.shuffle(Random(day.year * 10000 + day.month * 100 + day.day));
  final n = minutes <= 10 ? 2 : (minutes <= 20 ? 3 : 4);
  return pool.take(min(n, pool.length)).toList();
}

String daysWord(int n) {
  final a = n % 10, b = n % 100;
  if (a == 1 && b != 11) return 'день подряд';
  if (a >= 2 && a <= 4 && (b < 12 || b > 14)) return 'дня подряд';
  return 'дней подряд';
}

class Store {
  final SharedPreferences p;
  Store(this.p);
  bool get onboarded => p.getBool('onb') ?? false;
  int get level => p.getInt('level') ?? 1;
  int get minutes => p.getInt('min') ?? 10;
  int get hour => p.getInt('h') ?? 19;
  int get minute => p.getInt('m') ?? 0;
  int get streak => p.getInt('streak') ?? 0;
  String get last => p.getString('last') ?? '';
  List<String> get done =>
      p.getString('doneDay') == dayKey(DateTime.now()) ? (p.getStringList('done') ?? []) : [];
  List<YogaPose> get today => posesFor(DateTime.now(), level, minutes);
  bool get allDone => today.every((x) => done.contains(x.id));

  Future<void> normalize() async {
    final n = DateTime.now();
    final y = DateTime(n.year, n.month, n.day - 1);
    if (last != dayKey(n) && last != dayKey(y) && streak != 0) await p.setInt('streak', 0);
  }

  Future<void> saveSettings(int level, int minutes, int h, int m) async {
    await p.setInt('level', level);
    await p.setInt('min', minutes);
    await p.setInt('h', h);
    await p.setInt('m', m);
    await p.setBool('onb', true);
  }

  Future<void> complete(String id) async {
    final d = {...done, id}.toList();
    await p.setString('doneDay', dayKey(DateTime.now()));
    await p.setStringList('done', d);
    if (allDone && last != dayKey(DateTime.now())) {
      await p.setInt('streak', streak + 1);
      await p.setString('last', dayKey(DateTime.now()));
    }
  }
}

// ───────────────────────── Уведомления и виджет ─────────────────────────

final fln = FlutterLocalNotificationsPlugin();

Future<void> initNotifs() async {
  tzdata.initializeTimeZones();
  await fln.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  await fln
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.requestNotificationsPermission();
}

Future<void> _notify(int id, String title, String body, DateTime when) async {
  if (!when.isAfter(DateTime.now())) return;
  await fln.zonedSchedule(
    id,
    title,
    body,
    tz.TZDateTime.from(when, tz.UTC),
    const NotificationDetails(
        android: AndroidNotificationDetails('yoga', 'Напоминания о практике',
            importance: Importance.high, priority: Priority.high)),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
  );
}

Future<void> reschedule(Store s) async {
  await fln.cancelAll();
  final now = DateTime.now();
  for (var i = 0; i < 14; i++) {
    if (i == 0 && s.allDone) continue;
    final day = DateTime(now.year, now.month, now.day + i);
    final names = posesFor(day, s.level, s.minutes).map((e) => e.name).join(', ');
    await _notify(i * 2, 'Пора на коврик 🧘', 'Сегодня: $names. Сфоткай каждую позу, иначе серия не засчитается.',
        DateTime(day.year, day.month, day.day, s.hour, s.minute));
    final eveH = s.hour >= 20 ? 23 : 21;
    await _notify(i * 2 + 1, 'Серия сгорит! 🔥', 'Практика на сегодня не закрыта: $names. Ещё не поздно.',
        DateTime(day.year, day.month, day.day, eveH, 0));
  }
}

Future<void> sync(Store s) async {
  final left = s.today.where((x) => !s.done.contains(x.id)).length;
  try {
    await HomeWidget.saveWidgetData<String>('streak', '🔥 ${s.streak}');
    await HomeWidget.saveWidgetData<String>('label', daysWord(s.streak));
    await HomeWidget.saveWidgetData<String>('poses', s.today.map((e) => e.name).join(', '));
    await HomeWidget.saveWidgetData<String>(
        'status', left == 0 ? 'Сегодня всё готово ✅' : 'Осталось поз: $left. Не дай серии сгореть!');
    await HomeWidget.updateWidget(androidName: 'YogaWidget');
  } catch (_) {}
  try {
    await reschedule(s);
  } catch (_) {}
}

// ───────────────────────── UI ─────────────────────────

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final st = Store(await SharedPreferences.getInstance());
  await st.normalize();
  try {
    await initNotifs();
  } catch (_) {}
  runApp(MaterialApp(
    title: 'Yoga Streak',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: Root(st),
  ));
}

class Root extends StatefulWidget {
  final Store st;
  const Root(this.st, {super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  @override
  void initState() {
    super.initState();
    if (widget.st.onboarded) sync(widget.st);
  }

  @override
  Widget build(BuildContext context) => widget.st.onboarded
      ? HomePage(widget.st, onSettings: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Onboarding(widget.st, onDone: () {
            Navigator.pop(context);
            setState(() {});
          }))))
      : Onboarding(widget.st, onDone: () => setState(() {}));
}

class Onboarding extends StatefulWidget {
  final Store st;
  final VoidCallback onDone;
  const Onboarding(this.st, {required this.onDone, super.key});
  @override
  State<Onboarding> createState() => _OnbState();
}

class _OnbState extends State<Onboarding> {
  late int level = widget.st.level, minutes = widget.st.minutes, h = widget.st.hour, m = widget.st.minute;

  Widget _chips<T>(List<(T, String)> items, T value, void Function(T) onSel) => Wrap(
        spacing: 8,
        children: [
          for (final (v, t) in items) ChoiceChip(label: Text(t), selected: v == value, onSelected: (_) => setState(() => onSel(v)))
        ],
      );

  @override
  Widget build(BuildContext context) {
    final ts = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(title: const Text('Настроим под тебя')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('Твой уровень', style: ts),
        const SizedBox(height: 8),
        _chips([(1, 'Новичок'), (2, 'Уже занимаюсь')], level, (v) => level = v),
        const SizedBox(height: 24),
        Text('Сколько времени в день', style: ts),
        const SizedBox(height: 8),
        _chips([(10, '10 мин'), (20, '20 мин'), (30, '30 мин')], minutes, (v) => minutes = v),
        const SizedBox(height: 24),
        Text('Когда напоминать', style: ts),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.alarm),
          label: Text('${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}'),
          onPressed: () async {
            final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: h, minute: m));
            if (t != null) setState(() {
              h = t.hour;
              m = t.minute;
            });
          },
        ),
        const SizedBox(height: 32),
        FilledButton(
          onPressed: () async {
            await widget.st.saveSettings(level, minutes, h, m);
            await sync(widget.st);
            widget.onDone();
          },
          child: const Padding(padding: EdgeInsets.all(12), child: Text('Поехали')),
        ),
      ]),
    );
  }
}

class HomePage extends StatefulWidget {
  final Store st;
  final VoidCallback onSettings;
  const HomePage(this.st, {required this.onSettings, super.key});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  Store get st => widget.st;

  @override
  Widget build(BuildContext context) {
    final todayPoses = st.today;
    final done = st.done;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Yoga Streak'), actions: [
        IconButton(icon: const Icon(Icons.settings), onPressed: widget.onSettings),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Text('🔥 ${st.streak}', style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold)),
              Text(daysWord(st.streak), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(st.allDone ? 'Сегодня всё готово, серия сохранена ✅' : 'Закрой все позы до полуночи, иначе серия сгорит'),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Text('Практика на сегодня', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final p in todayPoses)
          Card(
            child: ListTile(
              leading: Icon(done.contains(p.id) ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: done.contains(p.id) ? Colors.green : null),
              title: Text(p.name),
              subtitle: Text(p.desc),
              trailing: const Icon(Icons.camera_alt),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => PoseScreen(p, st)));
                setState(() {});
                sync(st);
              },
            ),
          ),
      ]),
    );
  }
}

class PoseScreen extends StatefulWidget {
  final YogaPose pose;
  final Store st;
  const PoseScreen(this.pose, this.st, {super.key});
  @override
  State<PoseScreen> createState() => _PoseState();
}

class _PoseState extends State<PoseScreen> {
  bool busy = false;
  bool? ok;
  String? msg;
  File? img;

  Future<void> shoot() async {
    final x = await ImagePicker()
        .pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 1600);
    if (x == null) return;
    setState(() {
      busy = true;
      msg = null;
      ok = null;
      img = File(x.path);
    });
    final det = PoseDetector(options: PoseDetectorOptions(mode: PoseDetectionMode.single));
    try {
      final r = await det.processImage(InputImage.fromFilePath(x.path));
      if (r.isEmpty) {
        ok = false;
        msg = 'Не нашёл человека на фото. Встань целиком в кадр и включи свет.';
      } else {
        final (o, t) = evaluate(widget.pose, r.first.landmarks);
        ok = o;
        msg = t;
      }
    } catch (e) {
      ok = false;
      msg = 'Ошибка распознавания: $e';
    }
    await det.close();
    if (ok == true) await widget.st.complete(widget.pose.id);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pose;
    return Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(p.desc, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 8),
        const Text('Поставь телефон на опору в 2-3 метрах, чтобы тело влезло целиком, и нажми кнопку.'),
        const SizedBox(height: 16),
        if (img != null) ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(img!, height: 300, fit: BoxFit.cover)),
        const SizedBox(height: 16),
        if (busy) const Center(child: CircularProgressIndicator()),
        if (msg != null)
          Card(
            color: ok == true ? Colors.green.shade100 : Colors.red.shade100,
            child: Padding(padding: const EdgeInsets.all(16), child: Text(msg!)),
          ),
        const SizedBox(height: 16),
        if (ok == true)
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Дальше'))
        else
          FilledButton.icon(
            onPressed: busy ? null : shoot,
            icon: const Icon(Icons.camera_alt),
            label: Text(ok == false ? 'Попробовать ещё раз' : 'Сфотографировать'),
          ),
      ]),
    );
  }
}
