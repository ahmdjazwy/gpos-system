/// الورديات: فتح وإغلاق وردية الكاش ومطابقة الدرج.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../shift_actions.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// الورديات: فتح وإغلاق، وسجل يعرض لكل وردية خمسة حقول واضحة.
class ShiftsScreen extends StatefulWidget {
  const ShiftsScreen({super.key});

  @override
  State<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends State<ShiftsScreen> {
  late Future<List<Shift>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = context.read<AppState>().shifts.list();
  }

  Future<void> _openShift() async {
    final opened = await openShiftFlow(context);
    if (!mounted) return;
    if (opened) setState(_reload);
  }

  Future<void> _closeShift() async {
    final diff = await closeShiftFlow(context);
    if (!mounted) return;
    if (diff == null) return;
    setState(_reload);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          diff == 0
              ? L.tr('الوردية اتقفلت والفرق صفر')
              : '${L.tr('الفرق:')} ${Money.fmtCurrency(diff)}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('الورديات'))),
      body: FutureBuilder<List<Shift>>(
        future: _future,
        builder: (context, snapshot) {
          final shifts = snapshot.data ?? const <Shift>[];
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        state.activeShift == null ? L.tr('لا توجد وردية مفتوحة') : L.tr('وردية مفتوحة الآن'),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      if (state.activeShift != null)
                        Text(
                          '${state.activeShift!.userName} · ${L.tr('بدأت')} ${DateFormat('d MMM HH:mm', 'ar').format(DateTime.fromMillisecondsSinceEpoch(state.activeShift!.openedAt))}',
                          style: const TextStyle(fontSize: 11, color: AppColors.muted),
                        ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: state.activeShift == null ? _openShift : _closeShift,
                        child: Text(state.activeShift == null ? L.tr('فتح وردية') : L.tr('إغلاق الوردية')),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(L.tr('سجل الورديات'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              for (final shift in shifts) ShiftCard(shift: shift),
            ],
          );
        },
      ),
    );
  }
}

/// بطاقة وردية: الكاشير، البداية، النهاية، كاش البداية، الكاش المعدود، والفرق.
class ShiftCard extends StatelessWidget {
  const ShiftCard({super.key, required this.shift});

  final Shift shift;

  @override
  Widget build(BuildContext context) {
    final format = DateFormat('d MMM · HH:mm', 'ar');
    final diff = shift.difference;
    final diffColor = diff == null
        ? AppColors.muted
        : diff == 0
            ? AppColors.success
            : diff > 0
                ? AppColors.success
                : AppColors.danger;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: shift.isOpen ? context.gc.gold : AppColors.line,
                  child: Text(
                    shift.userName.characters.first,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 8),
                Text(shift.userName, style: const TextStyle(fontWeight: FontWeight.w800)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: shift.isOpen ? context.gc.gold : const Color(0xFFE7DCC2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    shift.isOpen ? L.tr('مفتوحة الآن') : L.tr('مغلقة'),
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _Field(label: L.tr('البداية'), value: format.format(DateTime.fromMillisecondsSinceEpoch(shift.openedAt))),
                _Field(
                  label: L.tr('النهاية'),
                  value: shift.closedAt == null
                      ? '—'
                      : format.format(DateTime.fromMillisecondsSinceEpoch(shift.closedAt!)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _Field(label: L.tr('كاش البداية'), value: Money.fmt(shift.opening), mono: true),
                _Field(
                  label: L.tr('الكاش عند العدّ'),
                  value: shift.counted == null ? '—' : Money.fmt(shift.counted!),
                  mono: true,
                ),
              ],
            ),
            const Divider(height: 18),
            Row(
              children: [
                Text(L.tr('الفرق (فعلي − متوقع)'),
                    style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                const Spacer(),
                Text(
                  diff == null ? L.tr('يُحسب عند الإغلاق') : Money.fmtCurrency(diff),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: diffColor),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value, this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: mono ? const [FontFeature.tabularFigures()] : null,
            ),
          ),
        ],
      ),
    );
  }
}
