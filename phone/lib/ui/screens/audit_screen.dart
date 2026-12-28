/// سجل التدقيق: يعرض كل حركة مسجّلة ويتحقق من سلسلة التجزئة.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// سجل التدقيق وفحص سلامة السلسلة.
class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  late Future<List<AuditEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().audit.recent(limit: 200);
  }

  Future<void> _checkFull() async {
    final state = context.read<AppState>();
    final broken = await state.audit.firstBroken();
    final head = await state.audit.headIssue();
    if (!mounted) return;
    final message = broken != null
        ? '${L.tr('السلسلة مكسورة عند الصف #')}${broken.seq} (${broken.action})'
        : (head ?? L.tr('السجل سليم: كل الصفوف موجودة وسلسلتها متصلة'));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('سجل التدقيق')),
        actions: [
          IconButton(
            tooltip: L.tr('فحص السلامة'),
            icon: const Icon(Icons.verified_outlined),
            onPressed: _checkFull,
          ),
        ],
      ),
      body: FutureBuilder<List<AuditEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final entries = snapshot.data!;
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${entry.seq}',
                            style: const TextStyle(fontSize: 10, color: AppColors.muted),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.action,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                          ),
                          Text(
                            format.format(DateTime.fromMillisecondsSinceEpoch(entry.ts)),
                            style: const TextStyle(fontSize: 10, color: AppColors.muted),
                          ),
                        ],
                      ),
                      if (entry.detail.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            entry.detail,
                            style: const TextStyle(fontSize: 11, color: AppColors.muted),
                          ),
                        ),
                      Text(
                        '${L.tr('المستخدم:')} ${entry.user}',
                        style: const TextStyle(fontSize: 10, color: AppColors.muted),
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
