
import 'package:flutter/material.dart';
import '../api.dart';
import '../models.dart';

class PointsScreen extends StatefulWidget {
  const PointsScreen({
    super.key,
    required this.api,
    required this.session,
    required this.onBalanceChanged,
  });
  final PacusApi api;
  final AuthSession session;
  final ValueChanged<Map<String, dynamic>> onBalanceChanged;
  @override State<PointsScreen> createState() => _PointsScreenState();
}

class _PointsScreenState extends State<PointsScreen> {
  Map<String, dynamic>? balance;
  final transactions = <Map<String, dynamic>>[];
  int page = 1;
  int totalPages = 1;
  bool loading = true;
  String? error;
  bool _fetching = false;

  @override void initState() { super.initState(); _load(reset: true); }

  Future<void> _adjustBalance() async {
    final balanceController = TextEditingController(text: ((balance?['balance'] as num?) ?? 0).ceil().toString());
    final reasonController = TextEditingController();
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Acrescentar pontos'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: balanceController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Novo saldo (igual ou maior)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(labelText: 'Motivo do acréscimo'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'balance': int.tryParse(balanceController.text) ?? -1,
              'reason': reasonController.text.trim().isEmpty ? null : reasonController.text.trim(),
            }),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    balanceController.dispose();
    reasonController.dispose();
    if (payload == null) return;

    try {
      await widget.api.request('/points/adjust', method: 'POST', body: payload);
      await _load(reset: true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted || _fetching) return;
    _fetching = true;
    if (reset) { page = 1; balance = null; }
    setState(() => loading = true);
    try {
      final results = await Future.wait<Map<String, dynamic>>([
        widget.api.getMap('/points/transactions?page=$page&pageSize=20'),
        if (balance == null) widget.api.getMap('/points'),
      ]);
      if (!mounted) return;
      final data = results.first;
      balance ??= results.last;
      widget.onBalanceChanged(balance!);
      setState(() {
        if (reset) transactions.clear();
        transactions.addAll((data['items'] as List? ?? []).whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)));
        totalPages = (data['totalPages'] as num?)?.toInt() ?? 1;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() {
        if (!reset && page > 1) page--;
        loading = false;
        error = e.toString();
      });
    } finally {
      _fetching = false;
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (widget.session.isAdult)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: loading || balance == null ? null : _adjustBalance,
                icon: const Icon(Icons.tune),
                label: const Text('Acrescentar pontos'),
              ),
            ),
          const SizedBox(height: 18),
          const Text('Movimentações', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          if (transactions.isEmpty && loading) const Center(child: CircularProgressIndicator()),
          for (final t in transactions)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text((t['taskTitle'] ?? t['reason'] ?? t['type'] ?? 'Movimentação').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(t['date']?.toString() ?? ''),
              trailing: Text((((t['points'] as num?)?.toInt() ?? 0) > 0 ? '+' : '') + (t['points'] ?? 0).toString().replaceAll('.', ',') + ' PP', style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          if (page < totalPages) OutlinedButton(onPressed: loading ? null : () { page++; _load(); }, child: const Text('Carregar mais')),
        ],
      ),
    );
}
