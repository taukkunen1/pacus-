import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/services.dart' show rootBundle;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../api.dart';
import '../models.dart';

class PacusScreen extends StatefulWidget {
  const PacusScreen({super.key, required this.api, required this.session});
  final PacusApi api;
  final AuthSession session;
  @override State<PacusScreen> createState() => _PacusScreenState();
}

class _PacusScreenState extends State<PacusScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  Map<String, dynamic>? pacus;
  String? error;
  late final AnimationController swim;
  bool _loading = false;
  bool _fresh = false;
  bool _foreground = true;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    swim = AnimationController(vsync: this, duration: const Duration(seconds: 6));
    snack = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
    _decodePets();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!_foreground || !mounted) return;
      if (_companion != null && _companion?['mealDay'] != DateTime.now().toIso8601String().split('T').first &&
          !_choosing && !_feeding && !_loading && !_buyingCompanion) {
        _loadCompanion();
      } else {
        setState(() {});
      }
    });
    if (_foreground) swim.repeat();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (!_paused && !swim.isAnimating) swim.repeat();
      _load();
    } else {
      swim.stop();
    }
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    atlas?.dispose();
    snack.dispose();
    swim.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || _choosing || _loading || _feeding || _buyingCompanion) return;
    setState(() { _loading = true; _fresh = false; });
    try {
      if (pacus == null) {
        final cached = await widget.api.readSnapshot('/pacus/me');
        if (!mounted) return;
        if (cached is Map<String, dynamic>) setState(() => pacus = cached);
      }
      await Future.wait<void>([_loadPacus(), _loadCompanion()]);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadPacus() async {
    try {
      final data = await widget.api.getMap('/pacus/me');
      if (mounted) setState(() { pacus = data; error = null; _fresh = true; });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Map<String, dynamic>? _companion;
  String? _companionError;
  bool _buyingCompanion = false;

  Future<void> _loadCompanion() async {
    try {
      final data = await widget.api.getMap('/pacus/companions/turtle');
      // The web and API releases can reach production at different times.
      if (data['morningComplete'] == null) {
        final today = await widget.api.getToday();
        data['morningComplete'] = today.date == data['mealDay'] &&
            today.tasks.every((task) => task.isDeleted ||
                task.period.toLowerCase() != 'morning' || task.isDone);
      }
      if (mounted) setState(() { _receivedAt = DateTime.now(); _companion = data; _companionError = null; });
    } catch (e) {
      if (mounted) setState(() => _companionError = e.toString());
    }
  }

  Future<void> _buyCompanion(int cost) async {
    if (_buyingCompanion || _loading || _companionError != null) return;
    setState(() => _buyingCompanion = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Adotar tartaruga'),
          content: Text('Usar $cost PP para adotar um ovo de tartaruga?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Adotar')),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final data = await widget.api.postMap('/pacus/companions/turtle', {});
      if (mounted) setState(() { _receivedAt = DateTime.now(); _companion = data; _companionError = null; });
      if (mounted && data['morningComplete'] == null) await _loadCompanion();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
        await _loadCompanion();
      }
    } finally {
      if (mounted) setState(() => _buyingCompanion = false);
    }
  }

  Widget _companionCard() {

    final cost = (_companion?['cost'] as num?)?.toInt();
    final balance = (_companion?['balance'] as num?) ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tartaruga', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (cost != null) ...[
              Text('Adote um ovo por $cost PP. A tartaruga cresce a cada dia encerrado.'),
              const SizedBox(height: 8),

              if (widget.session.isAdult)
                FilledButton.icon(
                  onPressed: _buyingCompanion || _choosing || _feeding || balance < cost ? null : () => _buyCompanion(cost),
                  icon: const Icon(Icons.egg_outlined),
                  label: Text(balance < cost ? 'Saldo insuficiente' : 'Adotar por $cost PP'),
                )
              else
                const Text('Um adulto da família pode fazer a adoção.'),
            ] else if (_companionError == null)
              const LinearProgressIndicator(),
            if (_companionError != null)
              TextButton(onPressed: _loadCompanion, child: const Text('Tentar carregar tartaruga novamente')),
          ],
        ),
      ),
    );
  }

  Future<void> _editState() async {
    final size = TextEditingController(text: ((pacus?['size'] as num?)?.toDouble() ?? 0).toString());
    final days = TextEditingController(text: (pacus?['totalClosedDays'] ?? 0).toString());
    final hue = TextEditingController(text: pacus?['colorHue']?.toString() ?? '');
    String stage = _stageKey(pacus?['stage']);

    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Ajustar estado do PACUS'),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(22),
                isExpanded: true,
                initialValue: stage,
                decoration: const InputDecoration(labelText: 'Estágio'),
                items: const [
                  DropdownMenuItem(value: 'egg', child: Text('Ovo')),
                  DropdownMenuItem(value: 'cracking', child: Text('Rachando')),
                  DropdownMenuItem(value: 'hatching', child: Text('Eclosão')),
                  DropdownMenuItem(value: 'baby', child: Text('Bebê')),
                  DropdownMenuItem(value: 'young', child: Text('Jovem')),
                  DropdownMenuItem(value: 'adult', child: Text('Adulto')),
                ],
                onChanged: (v) => setDialog(() => stage = v ?? stage),
              ),
              const SizedBox(height: 10),
              TextField(controller: size, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tamanho')),
              const SizedBox(height: 10),
              TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dias vividos')),
              const SizedBox(height: 10),
              TextField(controller: hue, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cor (0–359, vazio mantém)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'stage': stage,
                'size': double.tryParse(size.text),
                'totalClosedDays': int.tryParse(days.text),
                if (hue.text.trim().isNotEmpty) 'colorHue': int.tryParse(hue.text),
              }),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    size.dispose(); days.dispose(); hue.dispose();
    if (payload == null) return;

    try {
      await widget.api.request('/pacus/me/state', method: 'PUT', body: payload);
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  String _stageKey(dynamic raw) {
    final key = raw?.toString().toLowerCase() ?? 'egg';
    const valid = {'egg', 'cracking', 'hatching', 'baby', 'young', 'juvenile', 'adult'};
    if (!valid.contains(key)) return 'egg';
    return key == 'juvenile' ? 'young' : key;
  }

  String _stage(dynamic raw) {
    const labels = {
      'egg': 'Ovo',
      'cracking': 'Rachando',
      'hatching': 'Eclosão',
      'baby': 'Filhote',
      'young': 'Jovem',
      'adult': 'Adulto',
    };
    return labels[_stageKey(raw)] ?? 'Ovo';
  }

  static const species = ['dragon', 'dino', 'penguin', 'duck'];
  static const names = ['Dragão', 'Dinossauro', 'Pinguim', 'Patinho'];
  late final Timer _timer;
  DateTime _receivedAt = DateTime.now();
  bool _choosing = false;
  Map? get extra => _companion?['companion'] as Map?;
  int get _limit => (_companion?['mealLimit'] as num?)?.toInt() ?? 1;
  int get _served => (_companion?['mealsServed'] as num?)?.toInt() ??
      (_companion?['fedToday'] == true ? 1 : 0);
  int get _duration => (_companion?['satietyDuration'] as num?)?.toInt() ?? 86400;
  int get _seconds => (((_companion?['satietySeconds'] as num?)?.toInt() ?? 0) -
      DateTime.now().difference(_receivedAt).inSeconds).clamp(0, _duration).toInt();

  Future<void> _choose(int i) async {
    if (_choosing || extra != null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Escolher ${names[i]}?'),
        content: const Text('É grátis. A família pode escolher só um ovo. Depois de confirmar, não dá para trocar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar ovo')),
        ],
      ),
    );
    if (!mounted || ok != true || _choosing || extra != null) return;
    setState(() => _choosing = true);
    try {
      final data = await widget.api.postMap('/pacus/egg/${species[i]}', {});
      if (!mounted) return;
      setState(() { _receivedAt = DateTime.now(); _companion = data; _companionError = null; });
      if (mounted && data['morningComplete'] == null) await _loadCompanion();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      await _loadCompanion();
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  Widget _choices(bool enabled) => Column(children: [
    const SizedBox(height: 20),
    Text('Qual ovo você quer chocar?', style: Theme.of(context).textTheme.titleLarge),
    const Text('Escolha um dos quatro. É grátis!'),
    const SizedBox(height: 12),
    Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
      for (int i = 0; i < species.length; i++)
        OutlinedButton(
          onPressed: enabled && !_choosing && !_feeding && !_buyingCompanion ? () => _choose(i) : null,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (atlas != null) CustomPaint(size: const Size(94, 68),
              painter: _PixelPet(atlas!, false, 5, 23, 0, -1, i)),
            Text(names[i]), const SizedBox(height: 8),
          ]),
        ),
    ]),
  ]);

  Widget _meter() {
    final seconds = _seconds;
    final minutes = (seconds / 60).ceil();
    final value = seconds / _duration;
    final label = seconds == 0 ? (_companion?['hasEaten'] == true ? 'Com fome' : 'Pronto para o lanche')
        : 'Fome em ${minutes ~/ 60}h ${minutes % 60}min';
    return Padding(padding: const EdgeInsets.fromLTRB(10,8,10,0), child: Column(children: [
      Text('Saciedade ${(value * 100).ceil()}%'),
      const SizedBox(height: 5),
      LinearProgressIndicator(value: value, minHeight: 7, borderRadius: BorderRadius.circular(8),
        color: const Color(0xff437a70), backgroundColor: Colors.white),
      const SizedBox(height: 4),
      Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
    ]));
  }

  ui.Image? atlas;
  late final AnimationController snack;
  bool _feeding = false, _paused = false, _spriteError = false;
  Map? get turtle => _companion?['animal'] as Map?;

  Future<void> _decodePets() async {
    try {
      final data = await rootBundle.loadString('assets/pets.b64');
      final codec = await ui.instantiateImageCodec(base64Decode(data.trim()));
      try {
        final image = (await codec.getNextFrame()).image;
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() => atlas = image);
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _spriteError = true);
    }
  }

  bool get _morningComplete => _companion?['morningComplete'] == true;

  Future<void> _feed() async {
    if (!_morningComplete || _feeding || _loading || _buyingCompanion || _served >= _limit) return;
    setState(() => _feeding = true);
    try {
      final date = _companion?['mealDay'];
      final path = date == null ? '/pacus/feed' : '/pacus/feed?day=$date&portion=${_served + 1}';
      final data = await widget.api.postMap(path, {});
      if (!mounted) return;
      setState(() { _receivedAt = DateTime.now(); _companion = data; });
      if (mounted && data['morningComplete'] == null) await _loadCompanion();
      if (mounted && !_paused && !MediaQuery.disableAnimationsOf(context)) snack.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      await _loadCompanion();
    } finally {
      if (mounted) setState(() => _feeding = false);
    }
  }

  int _phase(Map? pet) => const ['egg','cracking','hatching','baby','young','adult']
      .indexOf(_stageKey(pet?['stage']));

  bool _naming = false;
  Future<void> _rename(String id, String key, String speciesLabel) async {
    final input = TextEditingController(text: pacus?[key]?.toString() ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nome do bichinho · $speciesLabel'),
        content: TextField(
          controller: input, autofocus: true, maxLength: 24,
          decoration: const InputDecoration(labelText: 'Nome', helperText: 'Visível para a família'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: input,
            builder: (_, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty || value.text.trim().length > 24
                  ? null : () => Navigator.pop(ctx, value.text.trim()),
              child: const Text('Salvar'),
            ),
          ),
        ],
      ),
    );
    input.dispose();
    if (name == null || !mounted) return;
    setState(() => _naming = true);
    try {
      final response = await widget.api.postMap('/pacus/names/$id', {'name': name});
      if (mounted) setState(() => pacus = {...?pacus, key: response['name']});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _naming = false);
    }
  }

  Widget _pet(Map? pet, bool shell, [int kind = -1]) {
    final label = kind >= 0 ? names[kind] : shell ? 'Tartaruga' : 'Axolote';
    final id = kind >= 0 ? 'companion' : shell ? 'turtle' : 'axolotl';
    final key = kind >= 0 ? 'companionName' : shell ? 'turtleName' : 'name';
    final nickname = pacus?[key]?.toString().trim() ?? '';
    final phase = _phase(pet);
    final days = (pet?['totalClosedDays'] as num?)?.toInt() ?? 0;
    final still = _paused || MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: kind >= 0 ? const Color(0xffe8e2ff) : shell ? const Color(0xffd8f5ea) : const Color(0xffffe7ed),
        borderRadius: BorderRadius.circular(22),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Color(0xff29254e), fontWeight: FontWeight.w700),
        child: Column(children: [
          Text(nickname.isEmpty ? label : nickname, textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17)),
          if (nickname.isNotEmpty) Text(label),
          TextButton(
            onPressed: _fresh && !_naming && !_loading ? () => _rename(id, key, label) : null,
            child: Text(nickname.isEmpty ? 'Dar nome' : 'Mudar nome'),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 282),
            child: AspectRatio(
              aspectRatio: 120 / 86,
              child: atlas == null
                ? Center(child: _spriteError ? const Text('Imagem indisponível') : const CircularProgressIndicator())
                : RepaintBoundary(child: AnimatedBuilder(
                    animation: Listenable.merge([swim, snack]),
                    builder: (_, _) => CustomPaint(painter: _PixelPet(
                      atlas!, shell, phase, days, still ? 0 : (swim.value * 48).floor() % 48,
                      still || !snack.isAnimating ? -1 : snack.value, kind,
                    )),
                  )),
            ),
          ),
          Text('${_stage(pet?['stage'])} · $days ${days == 1 ? "dia" : "dias"}', textAlign: TextAlign.center),
          if (phase >= 3 && _companion?['satietySeconds'] != null) _meter(),
          if (phase < 3) const Text('Não precisa comer', style: TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _pets() {
    final kind = species.indexOf(extra?['species']?.toString() ?? '');
    final ready = _phase(pacus) >= 3 || _phase(turtle) >= 3 || _phase(extra) >= 3;
    final both = _phase(extra) < 3 && _phase(pacus) >= 3 && _phase(turtle) >= 3;
    final balance = _companion?['balance'] as num?;
    final cost = _companion?['snackCost'] as num?;
    final fed = _served >= _limit;
    final online = _fresh && !_loading && _companionError == null && balance != null && cost != null;
    final canPay = online && balance >= cost;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(balance == null ? 'Meus bichinhos' : "Saldo: ${balance.toString().replaceAll('.', ',')} PP")),
        if (!MediaQuery.disableAnimationsOf(context))
          TextButton(onPressed: () => setState(() {
            _paused = !_paused;
            if (_paused) {
              swim.stop();
              snack.stop();
            } else {
              swim.repeat();
            }
          }), child: Text(_paused ? 'Animar' : 'Pausar')),
      ]),
      Row(children: [
        Expanded(child: _pet(pacus, false)),
        if (turtle != null) ...[const SizedBox(width: 10), Expanded(child: _pet(turtle, true))],
      ]),
      const SizedBox(height: 12),
      if (kind >= 0) ...[
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280),
          child: _pet(extra, false, kind))),
        const SizedBox(height: 12),
      ],
      if (ready && cost != null)
        Text('Lanches de hoje: $_served de $_limit', textAlign: TextAlign.center),
      if (ready && cost != null)
        FilledButton(
          onPressed: _morningComplete && canPay && !_choosing && !fed && !_feeding && !_buyingCompanion ? _feed : null,
          child: Text(_feeding ? 'Servindo…' : fed ? 'Lanches de hoje servidos' :
            !online || _companion?['morningComplete'] == null ? 'Atualize para servir' :
            !_morningComplete ? 'Conclua as tarefas da manhã para liberar o lanche' :
            !canPay ? 'Saldo insuficiente' :
            "Dar ${_served + 1}º lanche${both ? ' aos dois' : ''} · ${cost.toString().replaceAll('.', ',')} PP"),
        ),
      if (!_loading && (_companionError != null || (ready && !fed && !_morningComplete)))
        TextButton(onPressed: _load, child: const Text('Atualizar rotina e saldo')),
      const SizedBox(height: 6),
      Text(ready ? (_limit == 2
          ? 'Cada lanche vale para todos os pets nascidos e dá 12 horas de saciedade. Eles crescem e nunca morrem, mesmo com fome.'
          : 'Um lanche por dia. Mesmo com fome, eles crescem e nunca morrem.') :
          'O lanche fica disponível ao nascer.', textAlign: TextAlign.center),
      if (extra == null && _companion?['satietySeconds'] != null) _choices(online),
    ]);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(pacus?['name']?.toString() ?? 'PACUS')),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (pacus != null) _pets(),
          if (widget.session.isAdult) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _fresh && !_loading ? _editState : null, icon: const Icon(Icons.tune), label: const Text('Ajustar PACUS')),
          ],
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _stat('Estágio', _stage(pacus?['stage']))),
            const SizedBox(width: 10),
            Expanded(child: _stat('Dias vividos', (pacus?['totalClosedDays'] ?? 0).toString())),
            const SizedBox(width: 10),
            Expanded(child: _stat('Tamanho', ((pacus?['size'] as num?)?.toDouble() ?? 0).toStringAsFixed(1))),
          ]),
          const SizedBox(height: 20),
          if (turtle == null) _companionCard(),
          const SizedBox(height: 20),
          if ((pacus?['stageHistory'] as List?)?.isNotEmpty == true) ...[
            const Text('Estágios anteriores', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            for (final raw in (pacus!['stageHistory'] as List))
              ListTile(
                leading: const Icon(Icons.auto_awesome),
                title: Text(_stage((raw as Map)['stage'])),
                subtitle: Text(raw['reachedAt']?.toString().split('T').first ?? ''),
              ),
          ],
        ],
      ),
    ),
  );

  Widget _stat(String label, String value) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 10),
      child: Column(children: [
        Text(value, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(label, textAlign: TextAlign.center),
      ]),
    ),
  );
}

class _PixelPet extends CustomPainter {
  const _PixelPet(this.image, this.shell, this.phase, this.days, this.frame, this.snack, this.kind);
  final int kind;
  final ui.Image image;
  final bool shell;
  final int phase, days, frame;
  final double snack;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 86);
    final k = (frame + (shell ? 5 : 0)) % 48;
    final egg = phase < 3;
    final index = kind >= 0
        ? (egg ? 158 + kind * 3 + phase : 110 + kind * 12 + k % 12)
        : egg ? 100 + (shell ? 3 : 0) + phase : k + (shell ? 50 : 0);
    final scale = switch (phase) {
      3 => .62 + .06 * (days - 14).clamp(0, 4),
      4 => .92 + .06 * (days - 19).clamp(0, 3),
      5 => 1.16,
      _ => 1.14,
    };
    final t = k * math.pi / 24;
    final x = 60 + 2 * math.sin(2 * t);
    final jump = !egg && snack > .28 && snack < .74
        ? 7 * math.sin((snack - .28) * 13.65).abs() : 0.0;
    final y = 46 + 2 * math.cos(3 * t) - jump;
    final paint = Paint()..filterQuality = FilterQuality.none..isAntiAlias = false;
    canvas.drawOval(Rect.fromCenter(center: const Offset(60,75), width: 52 * scale, height: 6),
        Paint()..color = const Color(0x18372452));
    canvas.drawImageRect(image, Rect.fromLTWH((index % 10) * 100.0, (index ~/ 10) * 70.0, 100, 70),
        Rect.fromCenter(center: Offset(x,y), width: 100 * scale, height: 70 * scale), paint);
    if (!egg && snack >= 0) {
      void pixels(double left, double top, List<String> rows) {
        for (var r = 0; r < rows.length; r++) {
          for (var c = 0; c < rows[r].length; c++) {
            final pixel = rows[r][c];
            if (pixel == '.') continue;
            paint.color = switch (pixel) {
              'g' => const Color(0xff24816c),
              'w' => Colors.white,
              'y' => const Color(0xffffca54),
              _ => const Color(0xffec4574),
            };
            canvas.drawRect(Rect.fromLTWH(left + 2*c, top + 2*r, 2, 2), paint);
          }
        }
      }
      if (snack < .3) {
        pixels(x + (shell ? -21 : 11) * scale, 2 + snack * 130,
            const ['..gg.', '.ggg.', 'rrrrr', 'ryyyr', '.rrr.']);
      } else {
        for (var n = 0; n < 3; n++) {
          pixels(33.0 + n*21, 11 - (snack - .3)*32 + n%2*3,
              const ['.rr.rr.', 'rwrrrrr', 'rrrrrrr', '.rrrrr.', '..rrr..', '...r...']);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PixelPet old) => old.kind != kind || old.image != image || old.shell != shell ||
      old.frame != frame || old.days != days || old.phase != phase || old.snack != snack;
}
