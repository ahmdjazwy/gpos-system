/// التقارير: مبيعات، ربح، ضريبة، مصروفات، أفضل الأصناف، والتصدير.
library;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/money.dart';
import '../../core/report_export.dart';
import '../../data/repositories.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// تقرير اليوم: المبيعات، الربح، طرق الدفع، والأصناف القليلة.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late Future<SalesSummary> _future;
  late Future<List<Map<String, Object?>>> _margin;
  late Future<SalesSummary> _yesterday;
  late Future<List<Map<String, Object?>>> _byEmployee;
  int _rangeStart = 0;
  int _rangeEnd = 0;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final state = context.read<AppState>();
    _future = state.summaryToday();
    final now = DateTime.now();
    final startHour = int.tryParse(state.settings['day_start_hour'] ?? '0') ?? 0;
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(hours: startHour));
    _rangeStart = start.millisecondsSinceEpoch;
    _rangeEnd = now.millisecondsSinceEpoch + 1000;
    _margin = state.sales.marginByProduct(from: _rangeStart, to: _rangeEnd);
    _byEmployee = state.sales.byEmployee(from: _rangeStart, to: _rangeEnd);
    final span = _rangeEnd - _rangeStart;
    _yesterday = state.sales.summary(from: _rangeStart - span, to: _rangeStart);
  }

  Future<void> _export({required bool pdf}) async {
    final state = context.read<AppState>();
    setState(() => _exporting = true);
    try {
      final summary = await _future;
      final margin = await _margin;
      final day = DateTime.now();
      final file = pdf
          ? await ReportExport.writePdf(
              summary: summary,
              margin: margin,
              day: day,
              storeName: state.storeName,
            )
          : await ReportExport.writeCsv(
              ReportExport.csv(summary: summary, margin: margin, day: day),
              day,
            );
      await Share.shareXFiles([XFile(file.path)]);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${L.tr('تعذر التصدير:')} $error')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final lowStock = state.productList.where((product) => product.lowStock).toList();
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('تقارير اليوم'))),
      body: FutureBuilder<SalesSummary>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final summary = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Row(
                children: [
                  _StatCard(label: L.tr('المبيعات'), value: Money.fmtCurrency(summary.revenue)),
                  const SizedBox(width: 8),
                  _StatCard(label: L.tr('الفواتير'), value: '${summary.count}'),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _StatCard(label: L.tr('الربح'), value: Money.fmtCurrency(summary.profit)),
                  const SizedBox(width: 8),
                  _StatCard(label: L.tr('الخصومات'), value: Money.fmtCurrency(summary.discount)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _StatCard(label: L.tr('الصافي بعد المرتجع'), value: Money.fmtCurrency(summary.netRevenue)),
                  const SizedBox(width: 8),
                  _StatCard(
                      label: L.tr('هامش الربح'),
                      value: '${summary.marginPercent.toStringAsFixed(1)}%'),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _StatCard(label: L.tr('الضريبة'), value: Money.fmtCurrency(summary.tax)),
                  const SizedBox(width: 8),
                  _StatCard(label: L.tr('المرتجعات'), value: Money.fmtCurrency(summary.refunds)),
                ],
              ),
              const SizedBox(height: 8),
              FutureBuilder<SalesSummary>(
                future: _yesterday,
                builder: (context, yesterdaySnapshot) {
                  final yesterday = yesterdaySnapshot.data;
                  if (yesterday == null || yesterday.netRevenue <= 0) {
                    return const SizedBox.shrink();
                  }
                  final diff = summary.netRevenue - yesterday.netRevenue;
                  final pct = (diff * 100 / yesterday.netRevenue);
                  final up = diff >= 0;
                  return Card(
                    child: ListTile(
                      dense: true,
                      leading: Icon(up ? Icons.trending_up : Icons.trending_down,
                          color: up ? AppColors.success : AppColors.danger, size: 20),
                      title: Text(
                        '${L.tr('مقارنة بفترة أمس')}: ${pct.abs().toStringAsFixed(1)}% '
                        '${up ? L.tr('زيادة') : L.tr('نقص')}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${L.tr('أمس')}: ${Money.fmtCurrency(yesterday.netRevenue)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _exporting ? null : () => _export(pdf: false),
                      icon: const Icon(Icons.grid_on, size: 18),
                      label: Text(L.tr('تصدير Excel')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _exporting ? null : () => _export(pdf: true),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: Text(L.tr('تصدير PDF')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(L.tr('حسب طريقة الدفع'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              if (summary.byPayMethod.isEmpty)
                Text(L.tr('لا مبيعات اليوم'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              for (final entry in summary.byPayMethod.entries)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(entry.key, style: const TextStyle(fontSize: 13)),
                    trailing: Text(
                      Money.fmtCurrency(entry.value),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(L.tr('هامش ربح الأصناف'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, Object?>>>(
                future: _margin,
                builder: (context, marginSnapshot) {
                  if (!marginSnapshot.hasData) {
                    return const Padding(
                        padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                  }
                  final rows = marginSnapshot.data!;
                  if (rows.isEmpty) {
                    return Text(L.tr('لا مبيعات بعد'), style: const TextStyle(color: AppColors.muted, fontSize: 12));
                  }
                  return Column(
                    children: [
                      for (final row in rows)
                        Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            title: Text('${row['name']}', style: const TextStyle(fontSize: 13)),
                            subtitle: Text(
                              '${L.tr('كمية')} ${row['qty']} · ${L.tr('صافي')} ${Money.fmt((row['net'] as num).toInt())}'
                              '${L.tr(' · كلفة')} ${Money.fmt((row['cost'] as num).toInt())}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: Text(
                              Money.fmt((row['net'] as num).toInt() - (row['cost'] as num).toInt()),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(L.tr('مبيعات الموظفين'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, Object?>>>(
                future: _byEmployee,
                builder: (context, employeeSnapshot) {
                  if (!employeeSnapshot.hasData) {
                    return const Padding(
                        padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                  }
                  final rows = employeeSnapshot.data!;
                  if (rows.isEmpty) {
                    return Text(L.tr('لا مبيعات بعد'),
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
                            subtitle: Text(
                              '${row['count']} ${L.tr('فاتورة')} · ${L.tr('ربح')} ${Money.fmtCurrency((row['profit'] as num).toInt())}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: Text(
                              Money.fmtCurrency((row['total'] as num).toInt()),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(L.tr('قيمة المخزون'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              Builder(
                builder: (context) {
                  var costValue = 0;
                  var retailValue = 0;
                  for (final product in state.productList) {
                    if (!product.trackStock || product.stock <= 0) continue;
                    costValue += (product.stock * product.cost).round();
                    retailValue += (product.stock * product.price).round();
                  }
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Text(L.tr('بسعر التكلفة'),
                                  style: const TextStyle(fontSize: 12)),
                              const Spacer(),
                              Text(Money.fmtCurrency(costValue),
                                  style: const TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(L.tr('بسعر البيع'),
                                  style: const TextStyle(fontSize: 12)),
                              const Spacer(),
                              Text(Money.fmtCurrency(retailValue),
                                  style: const TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text(L.tr('الربح المتوقع'),
                                  style: const TextStyle(fontSize: 12)),
                              const Spacer(),
                              Text(Money.fmtCurrency(retailValue - costValue),
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: context.gc.bar)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(L.tr('أصناف قاربت على النفاد'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              if (lowStock.isEmpty)
                Text(L.tr('لا شيء'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              for (final product in lowStock)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text(product.name, style: const TextStyle(fontSize: 13)),
                    trailing: Text(
                      '${product.stock}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.gc.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
