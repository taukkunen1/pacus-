
import 'package:flutter/material.dart';
import '../api.dart';
import '../models.dart';

class StoreScreen extends StatefulWidget {
  const StoreScreen({
    super.key,
    required this.api,
    required this.session,
    this.onPendingChanged,
    required this.onBalanceChanged,
  });
  final PacusApi api;
  final AuthSession session;
  final ValueChanged<int>? onPendingChanged;
  final ValueChanged<Map<String, dynamic>> onBalanceChanged;
  @override State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  List<Map<String, dynamic>> items = [];
  List<Map<String, dynamic>> pending = [];
  int balance = 0;
  bool loading = true;
  String? error;
  bool _fetching = false;
  bool _fresh = false;

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (!mounted || _fetching) return;
    _fetching = true;
    setState(() { loading = true; _fresh = false; });
    final path = widget.session.isAdult ? '/store/items/all' : '/store/items';
    try {
      if (items.isEmpty) {
        final cached = await widget.api.readSnapshot(path);
        if (!mounted) return;
        if (cached is List) setState(() => items = _visibleItems(cached));
      }
      // Independent reads share a single round-trip window.
      final results = await Future.wait<dynamic>([
        widget.api.getMap('/points'),
        widget.api.getList(path),
        if (widget.session.isAdult) widget.api.getList('/store/redemptions/pending'),
      ]);
      if (!mounted) return;
      final points = results[0] as Map<String, dynamic>;
      final rawItems = results[1] as List<dynamic>;
      final rawPending = widget.session.isAdult ? results[2] as List<dynamic> : <dynamic>[];
      widget.onBalanceChanged(points);
      final pendingItems = rawPending.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      widget.onPendingChanged?.call(pendingItems.length);
      setState(() {
        items = _visibleItems(rawItems);
        pending = pendingItems;
        balance = (points['balance'] as num?)?.toInt() ?? 0;
        loading = false;
        _fresh = true;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString(); });
    } finally {
      _fetching = false;
    }
  }

  List<Map<String, dynamic>> _visibleItems(List<dynamic> raw) => raw
      .whereType<Map>()
      .map((entry) => Map<String, dynamic>.from(entry))
      .where((item) => item['category'] != 'screen_time' && item['screenTimeMinutes'] == null)
      .toList();

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _redeem(String id) async {
    try {
      await widget.api.request('/store/redemptions', method: 'POST', body: {'storeItemId': id});
      _snack('Resgate solicitado. Aguarde a aprovação de um adulto.');
      await _load();
    } catch (e) { _snack(e.toString()); }
  }

  Future<void> _review(String id, bool approve) async {
    try {
      await widget.api.request('/store/redemptions/' + id + (approve ? '/approve' : '/reject'), method: 'PUT');
      _snack(approve ? 'Resgate aprovado.' : 'Pedido encerrado sem desconto de pontos.');
      await _load();
    } catch (e) { _snack(e.toString()); }
  }

  Future<void> _toggle(Map<String, dynamic> item) async {
    try {
      await widget.api.request('/store/items/' + item['id'].toString() + '/active',
        method: 'PUT', body: {'active': item['active'] != true});
      await _load();
    } catch (e) { _snack(e.toString()); }
  }

  Future<void> _edit([Map<String, dynamic>? item]) async {
    final title = TextEditingController(text: item?['title']?.toString() ?? '');
    final description = TextEditingController(text: item?['description']?.toString() ?? '');
    final cost = TextEditingController(text: (item?['cost'] ?? 100).toString());
    final icon = TextEditingController(text: item?['icon']?.toString() ?? '🎁');
    final stock = TextEditingController(text: item?['stock']?.toString() ?? '');
    final daily = TextEditingController(text: item?['dailyLimit']?.toString() ?? '');
    String category = item?['category']?.toString() ?? 'other';

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(item == null ? 'Novo item' : 'Editar item'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: title, decoration: const InputDecoration(labelText: 'Título')),
                const SizedBox(height: 10),
                TextField(controller: description, decoration: const InputDecoration(labelText: 'Descrição')),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Custo em PP'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: icon, decoration: const InputDecoration(labelText: 'Ícone'))),
                ]),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  borderRadius: BorderRadius.circular(22),
                  isExpanded: true,
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items: const [
                    DropdownMenuItem(value: 'toy', child: Text('Brinquedo')),
                    DropdownMenuItem(value: 'activity', child: Text('Atividade')),
                    DropdownMenuItem(value: 'other', child: Text('Outro')),
                  ],
                  onChanged: (v) => setDialog(() => category = v ?? 'other'),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Estoque opcional'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: daily, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Limite/dia'))),
                ]),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (title.text.trim().isEmpty) return;
                Navigator.pop(context, {
                  'title': title.text.trim(),
                  'description': description.text.trim().isEmpty ? null : description.text.trim(),
                  'cost': int.tryParse(cost.text) ?? 0,
                  'category': category,
                  'icon': icon.text.trim().isEmpty ? null : icon.text.trim(),
                  'stock': int.tryParse(stock.text),
                  'dailyLimit': int.tryParse(daily.text),
                });
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );

    title.dispose(); description.dispose(); cost.dispose(); icon.dispose(); stock.dispose(); daily.dispose();
    if (result == null) return;

    try {
      if (item == null) {
        await widget.api.request('/store/items', method: 'POST', body: result);
      } else {
        await widget.api.request('/store/items/' + item['id'].toString(), method: 'PUT', body: result);
      }
      await _load();
    } catch (e) { _snack(e.toString()); }
  }

  String _category(dynamic value) {
    const labels = {'toy':'Brinquedo','activity':'Atividade','other':'Outro'};
    return labels[value?.toString()] ?? value?.toString() ?? 'Outro';
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (widget.session.isAdult)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _fresh ? () => _edit() : null,
                icon: const Icon(Icons.add),
                label: const Text('Novo item'),
              ),
            ),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (widget.session.isAdult && pending.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Resgates pendentes (${pending.length})', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            const Text('Pedidos antigos de tempo de tela podem ser encerrados sem desconto de pontos.'),
            const SizedBox(height: 10),
            for (final p in pending)
              Card(
                child: ListTile(
                  title: Text(p['itemTitle']?.toString() ?? 'Item'),
                  subtitle: Text((p['cost'] ?? 0).toString() + ' PP'),
                  trailing: Wrap(spacing: 6, children: [
                    IconButton(onPressed: _fresh ? () => _review(p['id'].toString(), true) : null, icon: const Icon(Icons.check_circle), tooltip: 'Aprovar'),
                    IconButton(onPressed: _fresh ? () => _review(p['id'].toString(), false) : null, icon: const Icon(Icons.cancel_outlined), tooltip: 'Encerrar sem desconto'),
                  ]),
                ),
              ),
          ],
          const SizedBox(height: 18),
          const Text('Recompensas', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          if (items.isNotEmpty && loading) const LinearProgressIndicator(),
          if (items.isEmpty && loading) const Center(child: CircularProgressIndicator()),
          if (items.isEmpty && !loading && error == null)
            const Text('Nenhuma recompensa disponível por enquanto.'),
          for (final item in items) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(item['icon']?.toString() ?? '🎁', style: const TextStyle(fontSize: 28)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(item['title']?.toString() ?? 'Item', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
                    Text((item['cost'] ?? 0).toString() + ' PP', style: const TextStyle(fontWeight: FontWeight.w900)),
                  ]),
                  if ((item['description']?.toString() ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(item['description'].toString()),
                  ],
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    Chip(label: Text(_category(item['category']))),
                    if (item['dailyLimit'] != null) Chip(label: Text('limite ' + item['dailyLimit'].toString() + 'x/dia')),
                    if (item['active'] == false) const Chip(label: Text('desativado')),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, children: [
                    if (item['active'] != false)
                      FilledButton.tonal(
                        onPressed: _fresh && balance >= ((item['cost'] as num?)?.toInt() ?? 0) ? () => _redeem(item['id'].toString()) : null,
                        child: const Text('Resgatar'),
                      ),
                    if (widget.session.isAdult) ...[
                      OutlinedButton(onPressed: _fresh ? () => _edit(item) : null, child: const Text('Editar')),
                      OutlinedButton(onPressed: _fresh ? () => _toggle(item) : null, child: Text(item['active'] == false ? 'Reativar' : 'Desativar')),
                    ],
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 10),
          ],

        ],
      ),
    );
}
