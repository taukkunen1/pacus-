import 'package:flutter/material.dart';

import '../models.dart';

String taskBenefit(DailyTask task) {
  final reason = task.reason?.trim() ?? '';
  if (reason.isNotEmpty) return reason;
  final title = task.title.toLowerCase();
  if (title.contains('dente')) return 'Escovar ajuda a proteger seus dentes.';
  if (title.contains('mochila')) return 'Você encontra o que precisa antes de sair.';
  if (title.contains('banho')) return 'O banho ajuda a cuidar da sua pele.';
  if (title.contains('cama')) return 'Seu lugar de descanso fica pronto para mais tarde.';
  if (RegExp('guardar|organizar|arrumar').hasMatch(title)) {
    return 'Fica mais fácil encontrar suas coisas depois.';
  }
  if (RegExp('ler |leitura|estudar').hasMatch(title)) {
    return 'Praticar um pouco ajuda a lembrar do que você aprendeu.';
  }
  return 'Planejar este passo ajuda a lembrar dele sem depender de avisos.';
}

// No API, preferences, draft queue, analytics or restorable routes.
// Only the current route owns the answers and checkmarks.
class PersonalRoutine extends StatefulWidget {
  const PersonalRoutine({super.key, required this.tasks});
  final List<DailyTask> tasks;

  @override
  State<PersonalRoutine> createState() => _PersonalRoutineState();
}

class _PersonalRoutineState extends State<PersonalRoutine> {
  late final tasks = widget.tasks.where((t) => !t.isDeleted && !t.isDone).toList();
  final done = <String>{};
  final cues = <String, String>{};
  final reasons = <String, String>{};
  final notes = <int, String>{};
  final selected = <int>{};
  bool journal = false;
  bool reordered = false;
  String feedback = '';
  static const prompts = [
    'O que consegui fazer hoje?',
    'O que foi difícil?',
    'O que pode facilitar amanhã?',
    'O que quero combinar com a família?',
  ];

  Future<bool> confirmExit() async {
    if (!reordered && done.isEmpty && cues.isEmpty && reasons.isEmpty && notes.isEmpty) {
      return true;
    }
    return await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Encerrar e apagar?'),
        content: const Text('As marcas, a ordem e os textos desta sessão vão sumir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Continuar aqui')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Apagar e sair')),
        ],
      ),
    ) ?? false;
  }

  Future<void> preview() async {
    final entries = [
      for (var i = 0; i < prompts.length; i++)
        if (selected.contains(i) && (notes[i] ?? '').isNotEmpty)
          ListTile(title: Text(prompts[i]), subtitle: Text(notes[i]!)),
    ];
    if (entries.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push<void>(context, MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: const Text('Em família')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('Cada pessoa pode contar como foi seu dia ou passar a vez.'),
          ...entries,
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar aos meus textos')),
        ]),
      ),
    ));
    if (mounted) setState(selected.clear);
  }

  Widget diary() => Column(children: [
    const Text('Diário de bordo familiar', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
    const Text('Responda só o que quiser. Escolha o que mostrar na tela durante a conversa. Nada será enviado.'),
    for (var i = 0; i < prompts.length; i++) ...[
      const SizedBox(height: 16),
      TextFormField(
        initialValue: notes[i],
        maxLength: 300,
        maxLines: 3,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: prompts[i], border: const OutlineInputBorder()),
        onChanged: (value) => setState(() {
          notes[i] = value.trim();
          if (notes[i]!.isEmpty) selected.remove(i);
        }),
      ),
      CheckboxListTile(
        title: const Text('Mostrar esta resposta'),
        value: selected.contains(i),
        onChanged: (notes[i] ?? '').isEmpty ? null : (v) => setState(() {
          if (v == true) {
            selected.add(i);
          } else {
            selected.remove(i);
          }
        }),
      ),
    ],
    FilledButton(onPressed: selected.isEmpty ? null : preview, child: const Text('Mostrar à família')),
  ]);

  void move(int index, int delta) {
    setState(() {
      reordered = true;
      final task = tasks.removeAt(index);
      tasks.insert(index + delta, task);
      feedback = 'Você escolheu uma ordem para o seu dia.';
    });
  }

  Widget step(int index) {
    final task = tasks[index];
    final id = task.id;
    final cue = cues[id] ?? task.planCue?.trim() ?? '';
    return Card(
      key: ValueKey(id),
      child: Column(children: [
        CheckboxListTile(
          title: Text(task.title),
          subtitle: cue.isEmpty ? null : Text('Quando $cue, vou fazer este passo.'),
          value: done.contains(id),
          onChanged: (checked) => setState(() {
            if (checked == true) {
              done.add(id);
              feedback = cue.isEmpty
                  ? 'Você marcou um passo. O que ajudou a começar?'
                  : 'Você marcou um passo do seu plano. Esse lembrete ajudou?';
            } else {
              done.remove(id);
              feedback = 'Você pode retomar no seu ritmo.';
            }
          }),
        ),
        Row(children: [
          IconButton(tooltip: 'Subir', onPressed: index == 0 ? null : () => move(index, -1),
              icon: const Icon(Icons.arrow_upward)),
          IconButton(tooltip: 'Descer', onPressed: index == tasks.length - 1 ? null : () => move(index, 1),
              icon: const Icon(Icons.arrow_downward)),
          const Expanded(child: Text('Escolher a ordem')),
        ]),
        ExpansionTile(
          title: const Text('Meu plano e meu motivo'),
          childrenPadding: const EdgeInsets.all(16),
          children: [
            Text(taskBenefit(task)),
            TextFormField(
              initialValue: reasons[id],
              maxLength: 140,
              decoration: const InputDecoration(labelText: 'Por que importa para mim?'),
              onChanged: (v) => reasons[id] = v,
            ),
            TextFormField(
              initialValue: cue,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Quando…', hintText: 'terminar o café'),
              onChanged: (v) => setState(() => cues[id] = v.trim()),
            ),
            Text('Eu faço: ${task.title}'),
          ],
        ),
      ]),
    );
  }

  bool leaving = false;

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: leaving,
    onPopInvokedWithResult: (popped, _) async {
      if (popped || leaving || !await confirmExit() || !mounted) return;
      setState(() => leaving = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
    },
    child: Scaffold(
      appBar: AppBar(title: const Text('Modo individual')),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Só nesta tela. Quem estiver com o aparelho pode ver. Ao sair ou recarregar, tudo aqui se apaga.'),
          const Text('As tarefas continuam pendentes na lista da família. Estas marcas não enviam avisos nem geram pontos.'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('Meus passos'), selected: !journal,
                onSelected: (_) => setState(() => journal = false)),
            ChoiceChip(label: const Text('Diário de bordo'), selected: journal,
                onSelected: (_) => setState(() => journal = true)),
          ]),
          const SizedBox(height: 12),
          if (journal) diary() else ...[
            if (tasks.isEmpty) const Text('Sem passos pendentes. Você pode abrir o diário.'),
            if (feedback.isNotEmpty) Semantics(liveRegion: true, child: Text(feedback)),
            Column(children: [for (var i = 0; i < tasks.length; i++) step(i)]),
          ],
        ]),
      ))),
    ),
  );
}
