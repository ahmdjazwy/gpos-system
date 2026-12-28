/// الجرد الدوري: عدّ الأصناف واعتماد الفروقات.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// الجرد الدوري: بدء جرد، عدّ الأصناف، واعتماد الفروقات (للمدير).
class StockCountScreen extends StatefulWidget {
  const StockCountScreen({super.key});

  @override
  State<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends State<StockCountScreen> {
  late Future<List<Map<String, Object?>>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().stockCounts.all();
  }

  Future<void> _start() async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null) return;
    try {
      final id = await state.stockCounts.start(user: user);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => _CountSheet(countId: id, userName: user.name)),
      );
      if (mounted) setState(_reload);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('الجرد الدوري'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _start,
        backgroundColor: context.gc.bar,
        foregroundColor: const Color(0xFFF3EAD7),
        icon: const Icon(Icons.playlist_add_check),
        label: Text(L.tr('جرد جديد')),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final counts = snapshot.data!;
          if (counts.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  L.tr('ما فيه جرد بعد.\nابدأ جرد جديد، عدّ الأصناف على الرف، وبعدها اعتمد الفروقات.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: counts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final count = counts[index];
              final approved = (count['status'] as String?) == 'approved';
              final ts = count['ts'] as int?;
              return Card(
                child: ListTile(
                  onTap: approved
                      ? null
                      : () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _CountSheet(
                                countId: count['id'] as String,
                                userName: (count['user_name'] as String?) ?? L.tr('مدير'),
                              ),
                            ),
                          );
                          if (mounted) setState(_reload);
                        },
                  leading: Icon(approved ? Icons.verified : Icons.pending_actions,
                      color: approved ? context.gc.bar : context.gc.gold),
                  title: Text(
                      '${L.tr('جرد')} ${ts == null ? '' : format.format(DateTime.fromMillisecondsSinceEpoch(ts))}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  subtitle: Text(approved ? L.tr('معتمد ومطبّق على المخزون') : L.tr('مفتوح، اضغط لتكمل العد'),
                      style: const TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left, color: AppColors.muted),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _CountSheet extends StatefulWidget {
  const _CountSheet({required this.countId, required this.userName});

  final String countId;
  final String userName;

  @override
  State<_CountSheet> createState() => _CountSheetState();
}

class _CountSheetState extends State<_CountSheet> {
  List<Map<String, Object?>>? _items;
  final Map<String, TextEditingController> _controllers = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await context.read<AppState>().stockCounts.items(widget.countId);
    if (!mounted) return;
    setState(() {
      _items = rows;
      for (final row in rows) {
        final id = row['product_id'] as String;
        _controllers.putIfAbsent(
            id, () => TextEditingController(text: '${row['counted'] ?? row['expected']}'));
      }
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _saveCounted(Map<String, Object?> row) async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null) return;
    final id = row['product_id'] as String;
    final value = double.tryParse(_controllers[id]?.text.trim() ?? '');
    if (value == null) return;
    await state.stockCounts.setCounted(
      countId: widget.countId,
      productId: id,
      counted: value,
      user: user,
    );
  }

  Future<void> _approve() async {
    final state = context.read<AppState>();
    final user = state.currentUser;
    if (user == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('اعتماد الجرد')),
        content: Text(L.tr('المخزون يصير مطابق للعدد الفعلي، والفروقات تتسجل في الحركات. تكمل؟')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('اعتمد'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final changed = await state.stockCounts.approve(countId: widget.countId, user: user);
      await state.refreshProducts();
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${L.tr('تم الاعتماد،')} $changed صنف تعدّل')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('عدّ الأصناف'))),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 110),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final row = items[index];
                final id = row['product_id'] as String;
                final expected = (row['expected'] as num?)?.toDouble() ?? 0;
                return Card(
                  child: ListTile(
                    title: Text((row['name'] as String?) ?? id,
                        style: const TextStyle(fontSize: 13.5)),
                    subtitle: Text('${L.tr('في النظام:')} $expected',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    trailing: SizedBox(
                      width: 92,
                      child: TextField(
                        controller: _controllers[id],
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textAlign: TextAlign.center,
                        onSubmitted: (_) => _saveCounted(row),
                        onEditingComplete: () => _saveCounted(row),
                        decoration: InputDecoration(labelText: L.tr('العدد')),
                      ),
                    ),
                  ),
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _busy ? null : _approve,
            icon: const Icon(Icons.verified_outlined),
            label: Text(_busy ? L.tr('جاري الاعتماد...') : L.tr('اعتماد الجرد وتطبيق الفروقات')),
            style: FilledButton.styleFrom(
              backgroundColor: context.gc.bar,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ),
    );
  }
}
