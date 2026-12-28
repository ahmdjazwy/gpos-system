/// حضور وانصراف الموظفين: زر دخول/خروج وسجل اليوم ومجموع الساعات.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/i18n.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  late Future<List<Map<String, Object?>>> _records;
  late Future<List<Map<String, Object?>>> _totals;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final state = context.read<AppState>();
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    _records = state.attendance.since(start);
    _totals = state.attendance.hoursByUser(
      from: start,
      to: now.millisecondsSinceEpoch + 1000,
    );
  }

  String _time(int millis) =>
      DateFormat('HH:mm').format(DateTime.fromMillisecondsSinceEpoch(millis));

  String _duration(int ms) {
    final minutes = (ms / 60000).round();
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return hours == 0 ? '$rest ${L.tr('دقيقة')}' : '$hours ${L.tr('ساعة')} $rest';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.currentUser;
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        title: Text(L.tr('حضور الموظفين')),
        actions: [
          IconButton(
            tooltip: L.tr('تحديث'),
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_reload),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (user != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(user.name,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(height: 10),
                    FutureBuilder<Map<String, Object?>?>(
                      future: state.attendance.openFor(user.id),
                      builder: (context, snapshot) {
                        final open = snapshot.data;
                        final inside = open != null;
                        return FilledButton.icon(
                          onPressed: () async {
                            if (inside) {
                              await state.attendance.clockOut(user);
                            } else {
                              await state.attendance.clockIn(user);
                            }
                            if (!context.mounted) return;
                            setState(_reload);
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: inside ? AppColors.danger : context.gc.bar,
                          ),
                          icon: Icon(inside ? Icons.logout : Icons.login),
                          label: Text(inside
                              ? '${L.tr('انصراف')} · ${L.tr('دخلت')} ${_time(open['in_ts'] as int)}'
                              : L.tr('تسجيل حضور')),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text(L.tr('مجموع ساعات اليوم'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _totals,
            builder: (context, snapshot) {
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty) {
                return Text(L.tr('لا سجلات اليوم'),
                    style: const TextStyle(color: AppColors.muted, fontSize: 12));
              }
              return Column(
                children: [
                  for (final row in rows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        title: Text('${row['name']}', style: const TextStyle(fontSize: 13)),
                        trailing: Text(_duration(row['ms'] as int),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(L.tr('سجل اليوم'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _records,
            builder: (context, snapshot) {
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty) {
                return Text(L.tr('لا سجلات اليوم'),
                    style: const TextStyle(color: AppColors.muted, fontSize: 12));
              }
              return Column(
                children: [
                  for (final row in rows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        title: Text('${row['user_name']}',
                            style: const TextStyle(fontSize: 13)),
                        subtitle: Text(
                          '${L.tr('دخل')} ${_time(row['in_ts'] as int)}'
                          '${row['out_ts'] == null ? ' · ${L.tr('لسه داخل')}' : ' · ${L.tr('خرج')} ${_time(row['out_ts'] as int)}'}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
