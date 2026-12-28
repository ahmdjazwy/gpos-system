/// نبض اليوم: شريط أرقام يظهر للمالك أول ما يفتح شاشة البيع.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../screens/debts_screen.dart';
import '../screens/expiry_screen.dart';
import '../theme/app_theme.dart';

class DayPulseCard extends StatefulWidget {
  const DayPulseCard({super.key});

  @override
  State<DayPulseCard> createState() => _DayPulseCardState();
}

class _DayPulseCardState extends State<DayPulseCard> {
  late Future<DayPulse> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().dayPulse();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DayPulse>(
      future: _future,
      builder: (context, snapshot) {
        final pulse = snapshot.data;
        if (pulse == null) return const SizedBox.shrink();
        final change = pulse.changePercent;
        return Container(
          margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: context.gc.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.tr('مبيعات اليوم'),
                          style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                      Text(
                        Money.fmtCurrency(pulse.revenue),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  if (pulse.yesterdayRevenue > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: (pulse.up ? AppColors.success : AppColors.danger)
                            .withOpacity(0.12),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(pulse.up ? Icons.arrow_upward : Icons.arrow_downward,
                              size: 12,
                              color: pulse.up ? AppColors.success : AppColors.danger),
                          Text(
                            '${change.abs().toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: pulse.up ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Spacer(),
                  Text('${pulse.salesCount} ${L.tr('فاتورة')}',
                      style: const TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _Pill(
                      icon: Icons.payments_outlined,
                      label: L.tr('الكاش في الدرج'),
                      value: Money.fmtCurrency(pulse.cashInDrawer),
                    ),
                    if (pulse.unpaidCount > 0)
                      _Pill(
                        icon: Icons.hourglass_bottom,
                        label: '${L.tr('ديون')} (${pulse.unpaidCount})',
                        value: Money.fmtCurrency(pulse.unpaidTotal),
                        tone: AppColors.danger,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const DebtsScreen()),
                        ),
                      ),
                    if (pulse.lowStockCount > 0)
                      _Pill(
                        icon: Icons.inventory_2_outlined,
                        label: L.tr('ناقص'),
                        value: '${pulse.lowStockCount}',
                        tone: AppColors.gold,
                      ),
                    if (pulse.expiringCount > 0)
                      _Pill(
                        icon: Icons.event_busy,
                        label: L.tr('صلاحية'),
                        value: '${pulse.expiringCount}',
                        tone: AppColors.danger,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const ExpiryScreen()),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.value,
    this.tone,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = tone ?? AppColors.muted;
    final content = Container(
      margin: const EdgeInsetsDirectional.only(end: 6),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 10.5, color: color)),
          const SizedBox(width: 4),
          Text(value,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(9), child: content);
  }
}
