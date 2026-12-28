/// الصلاحية: الدفعات اللي قرب تنتهي والمخزون الراكد.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// تقرير الصلاحية والمخزون الراكد: اللي قرب ينتهي، واللي ما تحرك من مدة.
class ExpiryScreen extends StatefulWidget {
  const ExpiryScreen({super.key});

  @override
  State<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends State<ExpiryScreen> {
  late Future<List<Map<String, Object?>>> _expiring;
  late Future<List<Map<String, Object?>>> _dead;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final state = context.read<AppState>();
    _expiring = state.batches.nearExpiry();
    _dead = state.batches.deadStock();
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM yyyy', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('الصلاحية والمخزون الراكد'))),
      body: RefreshIndicator(
        onRefresh: () async => setState(_reload),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            _SectionTitle(L.tr('قرب ينتهي (٣٠ يوم)')),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _expiring,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Padding(
                      padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                final rows = snapshot.data!;
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(L.tr('ما فيه دفعات قريبة الانتهاء.'),
                        style: const TextStyle(color: AppColors.muted)),
                  );
                }
                return Column(
                  children: [
                    for (final row in rows)
                      Card(
                        child: ListTile(
                          leading: Icon(Icons.event_busy, color: context.gc.accent),
                          title: Text((row['name'] as String?) ?? '',
                              style: const TextStyle(fontSize: 13.5)),
                          subtitle: Text(
                            '${L.tr('كمية')} ${row['qty']} · ${L.tr('تنتهي')} ${format.format(DateTime.fromMillisecondsSinceEpoch(row['expiry_ts'] as int))}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            _SectionTitle(L.tr('مخزون راكد (ما تحرك من ٦٠ يوم)')),
            FutureBuilder<List<Map<String, Object?>>>(
              future: _dead,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Padding(
                      padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                final rows = snapshot.data!;
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(L.tr('ما فيه مخزون راكد، كل الأصناف تتحرك.'),
                        style: const TextStyle(color: AppColors.muted)),
                  );
                }
                return Column(
                  children: [
                    for (final row in rows)
                      Card(
                        child: ListTile(
                          leading: Icon(Icons.inventory_2_outlined, color: context.gc.gold),
                          title: Text((row['name'] as String?) ?? '',
                              style: const TextStyle(fontSize: 13.5)),
                          subtitle: Text('${L.tr('الكمية في المخزن:')} ${row['stock']}',
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
    );
  }
}
