import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

int calendarDay(DateTime now) =>
    DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

class PersonalReminder {
  PersonalReminder(this.text, this.minute, this.anchor);
  String text;
  int minute, anchor;
  int lastShown = -1, lastIndependent = -1, count = 0;
  bool enabled = true, adaptive = true;

  int get interval => !adaptive || count < 3 ? 1 : count < 6 ? 2 : count < 9 ? 3 : 0;
  String get time => '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  String get frequency => !enabled || interval == 0 ? 'Pausado' :
      interval == 1 ? 'Todos os dias' : 'A cada $interval dias';

  bool due(DateTime now) {
    final day = calendarDay(now);
    final elapsed = now.hour * 60 + now.minute - minute;
    return enabled && interval > 0 && day >= anchor && (day - anchor) % interval == 0 &&
        lastShown != day && lastIndependent != day && elapsed >= 0 && elapsed < 5;
  }

  bool remember(DateTime now) {
    final day = calendarDay(now);
    if (!enabled || interval == 0 || lastShown == day || lastIndependent == day ||
        now.hour * 60 + now.minute >= minute) return false;
    lastIndependent = day;
    if (adaptive && ++count % 3 == 0) anchor = day;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'text': text, 'minute': minute, 'anchor': anchor, 'count': count,
    'shown': lastShown, 'independent': lastIndependent, 'enabled': enabled, 'adaptive': adaptive,
  };

  factory PersonalReminder.read(Map<String, dynamic> m) =>
      PersonalReminder(m['text'] as String, m['minute'] as int, m['anchor'] as int)
        ..count = m['count'] as int
        ..lastShown = m['shown'] as int
        ..lastIndependent = m['independent'] as int
        ..enabled = m['enabled'] as bool
        ..adaptive = m['adaptive'] as bool;
}

class ReminderHost extends StatefulWidget {
  const ReminderHost({super.key, required this.userId, required this.child});
  final String userId;
  final Widget child;

  static void open(BuildContext context) =>
      context.findAncestorStateOfType<_ReminderHostState>()?.open();

  @override
  State<ReminderHost> createState() => _ReminderHostState();
}

class _ReminderHostState extends State<ReminderHost> {
  final entries = <PersonalReminder>[];
  final changes = ValueNotifier<int>(0);
  Timer? timer;
  SharedPreferences? store;
  String get key => 'pacus.reminders.v1.${widget.userId}';
  bool editing = false;
  late final Future<void> ready;

  @override
  void initState() {
    super.initState();
    ready = load();
  }

  Future<void> load() async {
    try {
      store = await SharedPreferences.getInstance();
      final data = store!.getString(key);
      if (data != null) {
        entries.addAll((jsonDecode(data) as List).cast<Map<String, dynamic>>().map(PersonalReminder.read).toList());
      }
    } catch (_) {
      store = null;
    }
    if (!mounted) return;
    timer = Timer.periodic(const Duration(seconds: 15), (_) => check());
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) check(); });
  }

  void check() {
    if (editing || ModalRoute.of(context)?.isCurrent == false || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    final now = DateTime.now();
    final due = entries.where((e) => e.due(now)).toList();
    if (due.isEmpty) return;
    for (final e in due) {
      e.lastShown = calendarDay(now);
    }
    save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(due.map((e) => e.text).join('\n')),
      duration: const Duration(seconds: 12), showCloseIcon: true,
    ));
  }

  Future<void> save() async {
    changes.value++;
    try {
      final ok = entries.isEmpty ? await store?.remove(key) : await store?.setString(key, jsonEncode(entries));
      if (ok == true) return;
    } catch (_) {
      // In private browsing, keep the session usable without promising persistence.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível salvar os avisos neste navegador.')));
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    changes.dispose();
    super.dispose();
  }

  Future<void> edit(BuildContext ctx, [PersonalReminder? item]) async {
    final minutes = item?.minute ?? 480;
    var time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    var message = item?.text ?? '';
    var adaptive = item?.adaptive ?? true;
    final accepted = await showDialog<bool>(context: ctx, builder: (dialog) =>
      StatefulBuilder(builder: (context, refresh) => AlertDialog(
        title: const Text('Meu lembrete'),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(initialValue: message, maxLength: 70,
            decoration: const InputDecoration(labelText: 'Mensagem', hintText: 'Guardar os carrinhos'),
            onChanged: (value) => refresh(() => message = value)),
          TextButton.icon(icon: const Icon(Icons.schedule), label: Text(time.format(context)),
            onPressed: () async {
              final value = await showTimePicker(context: context, initialTime: time);
              if (value != null && context.mounted) refresh(() => time = value);
            }),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Diminuir aos poucos'),
            value: adaptive, onChanged: (v) => refresh(() => adaptive = v)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancelar')),
          FilledButton(onPressed: message.trim().isEmpty ? null : () => Navigator.pop(dialog, true),
            child: const Text('Salvar')),
        ],
      )));
    if (accepted != true || !mounted) return;
    final day = calendarDay(DateTime.now());
    final e = item ?? PersonalReminder('', 0, day);
    if (e.adaptive != adaptive || e.text != message.trim()) {
      e.count = 0;
      e.anchor = day;
    }
    e.text = message.trim();
    e.minute = time.hour * 60 + time.minute;
    e.adaptive = adaptive;
    if (item == null) entries.add(e);
    entries.sort((a,b) => a.minute.compareTo(b.minute));
    await save();
  }

  Future<void> open() async {
    await ready;
    if (!mounted || editing) return;
    editing = true;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (ctx) => Scaffold(
      appBar: AppBar(title: const Text('Meus lembretes')),
      body: ValueListenableBuilder<int>(valueListenable: changes, builder: (_, _, _) =>
        ListView(padding: const EdgeInsets.all(18), children: [
          const Text('Os avisos aparecem com o PACUS aberto e visível, no horário deste aparelho. Ficam neste navegador. Quem usar seu perfil pode vê-los.'),
          const SizedBox(height: 12),
          const Text('Antes do aviso, toque em “Lembrei sozinho” para pular o de hoje. Com a redução ligada, após 3 dias assim o aviso passa a cada 2 dias. Após 6, a cada 3 dias. Aos 9, ele pausa. Os dias não precisam ser seguidos.'),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: () => edit(ctx), icon: const Icon(Icons.add), label: const Text('Criar lembrete')),
          for (final e in entries) Card(child: Column(children: [
            ListTile(title: Text(e.text), subtitle: Text('${e.time} · ${e.frequency}'),
              onTap: () => edit(ctx, e),
              trailing: IconButton(tooltip: 'Excluir lembrete', icon: const Icon(Icons.delete_outline),
                onPressed: () { entries.remove(e); save(); })),
            Wrap(alignment: WrapAlignment.center, children: [
              if (e.enabled && e.interval != 0 && DateTime.now().hour * 60 + DateTime.now().minute < e.minute)
                TextButton(
                  onPressed: e.lastIndependent == calendarDay(DateTime.now()) ? null : () {
                    if (e.remember(DateTime.now())) save();
                  },
                  child: Text(e.lastIndependent == calendarDay(DateTime.now()) ? 'Hoje já lembrei' : 'Lembrei sozinho')),
              TextButton(onPressed: () {
                if (e.interval == 0) { e.count = 0; e.enabled = true; }
                else { e.enabled = !e.enabled; }
                save();
              }, child: Text(e.enabled && e.interval > 0 ? 'Pausar' : 'Retomar')),
              if (e.interval > 1) TextButton(onPressed: () { e.count = 0; save(); }, child: const Text('Voltar a avisar todo dia')),
            ]),
          ])),
        ])),
    )));
    editing = false;
    if (mounted) check();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
