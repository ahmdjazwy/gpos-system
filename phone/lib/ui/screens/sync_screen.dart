/// المزامنة بين جهازين: تشغيل الخادم، عنوان الجهاز الثاني، والتعارضات.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/i18n.dart';
import '../../core/sync.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  final _hostController = TextEditingController();
  List<String> _addresses = const [];
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    final state = context.read<AppState>();
    _hostController.text = state.settings['sync_peer_host'] ?? '';
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    final addresses = await context.read<AppState>().sync.localAddresses();
    if (!mounted) return;
    setState(() => _addresses = addresses);
  }

  @override
  void dispose() {
    _hostController.dispose();
    super.dispose();
  }

  Future<void> _syncNow() async {
    final state = context.read<AppState>();
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await state.saveSetting('sync_peer_host', _hostController.text.trim());
      state.startSyncLoop();
      final result = await state.syncNow(_hostController.text);
      if (!mounted) return;
      setState(() => _message = '${L.tr('تمت المزامنة')} · ${SyncService.describe(result)}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _message = '${L.tr('تعذر الاتصال بالجهاز الثاني')} · $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final device = state.db.deviceId;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('المزامنة بين جهازين'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    L.tr('كل جهاز يبيع لوحده ويشتغل بدون إنترنت. لما يكونون على نفس شبكة الواي فاي، اضغط "مزامنة الآن" في واحد منهم عشان الأصناف والكميات تتوافق.'),
                    style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(L.tr('تشغيل المزامنة على هذا الجهاز'),
                        style: const TextStyle(fontSize: 13)),
                    value: state.syncEnabled,
                    onChanged: (value) async {
                      await state.setSyncEnabled(value);
                      if (value) await _loadAddresses();
                    },
                    activeColor: context.gc.bar,
                  ),
                  if (state.syncEnabled) ...[
                    Text('${L.tr('معرّف الجهاز')}: $device',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                    const SizedBox(height: 4),
                    Text(
                      _addresses.isEmpty
                          ? L.tr('ما لقينا عنوان شبكة. تأكد إن الواي فاي شغّال.')
                          : '${L.tr('عنوان هذا الجهاز')}: ${_addresses.join(' · ')} · ${L.tr('المنفذ')} ${state.sync.port}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _hostController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: L.tr('عنوان الجهاز الثاني (IP)'),
                        helperText: L.tr('مثال: 192.168.1.5'),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: const Icon(Icons.sync),
                      label: Text(_busy ? L.tr('جارٍ المزامنة...') : L.tr('مزامنة الآن')),
                    ),
                  ],
                  if (state.syncEnabled && state.syncLoopRunning)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        L.tr('المزامنة تشتغل لوحدها كل 10 ثواني طول ما الجهاز الثاني مفتوح على نفس الشبكة.'),
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_message!, style: const TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const Icon(Icons.report_problem_outlined),
              title: Text(L.tr('التعارضات'), style: const TextStyle(fontSize: 13)),
              subtitle: Text(L.tr('أصناف اتعدّلت في الجهازين قبل المزامنة'),
                  style: const TextStyle(fontSize: 11)),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SyncConflictsScreen()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// قائمة التعارضات: المالك يختار كمية أي جهاز.
class SyncConflictsScreen extends StatefulWidget {
  const SyncConflictsScreen({super.key});

  @override
  State<SyncConflictsScreen> createState() => _SyncConflictsScreenState();
}

class _SyncConflictsScreenState extends State<SyncConflictsScreen> {
  late Future<List<SyncConflict>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().sync.openConflicts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('التعارضات')),
        actions: [
          IconButton(
            tooltip: L.tr('تحديث'),
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reload),
          ),
        ],
      ),
      body: FutureBuilder<List<SyncConflict>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snapshot.data!;
          if (list.isEmpty) {
            return Center(
              child: Text(L.tr('ما فيه تعارضات'),
                  style: const TextStyle(color: AppColors.muted)),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final conflict = list[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(conflict.name,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(SyncService.describeConflict(conflict),
                          style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () async {
                                await context
                                    .read<AppState>()
                                    .sync
                                    .resolveConflict(conflict, keep: 'local');
                                if (!context.mounted) return;
                                await context.read<AppState>().refreshProducts();
                                setState(_reload);
                              },
                              child: Text(L.tr('كمية هذا الجهاز')),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: FilledButton(
                              onPressed: () async {
                                await context
                                    .read<AppState>()
                                    .sync
                                    .resolveConflict(conflict, keep: 'remote');
                                if (!context.mounted) return;
                                await context.read<AppState>().refreshProducts();
                                setState(_reload);
                              },
                              style: FilledButton.styleFrom(backgroundColor: context.gc.bar),
                              child: Text(L.tr('كمية الجهاز الثاني')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
