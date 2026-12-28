/// الإعدادات: بيانات المحل، الضريبة، الثيم، اللغة، المستخدمين، والنسخ الاحتياطي.
library;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/backup.dart';

import 'dart:io';

import '../../core/build_config.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import 'audit_screen.dart';
import '../../core/i18n.dart';

/// الإعدادات: بيانات المتجر، المحافظ، سجل التدقيق، والخروج.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _store;
  late final TextEditingController _footer;
  late final TextEditingController _wallets;
  late final TextEditingController _dayStart;
  late final TextEditingController _taxRate;
  late final TextEditingController _ownerPhone;
  late final TextEditingController _driverPhone;
  late bool _taxOn;
  late bool _taxIncluded;
  late bool _dailySummary;
  late bool _blockZeroStock;

  @override
  void initState() {
    super.initState();
    final settings = context.read<AppState>().settings;
    _store = TextEditingController(text: settings['store_name'] ?? '');
    _footer = TextEditingController(text: settings['receipt_footer'] ?? '');
    _wallets = TextEditingController(
      text: (settings['wallets'] ?? '').split('|').where((w) => w.isNotEmpty).join(L.tr('، ')),
    );
    _dayStart = TextEditingController(text: settings['day_start_hour'] ?? '0');
    _taxRate = TextEditingController(text: settings['tax_rate'] ?? '0');
    _taxOn = settings['tax_enabled'] == '1';
    _taxIncluded = settings['tax_included'] == '1';
    _ownerPhone = TextEditingController(text: settings['owner_phone'] ?? '');
    _driverPhone = TextEditingController(text: settings['driver_phone'] ?? '');
    _dailySummary = (settings['daily_summary_enabled'] ?? '1') == '1';
    _blockZeroStock = (settings['block_zero_stock'] ?? '1') == '1';
  }

  @override
  void dispose() {
    _store.dispose();
    _footer.dispose();
    _wallets.dispose();
    _dayStart.dispose();
    _taxRate.dispose();
    _ownerPhone.dispose();
    _driverPhone.dispose();
    super.dispose();
  }

  Future<void> _backup() async {
    try {
      final file = await Backup.exportCopy();
      await Share.shareXFiles([XFile(file.path)], text: L.tr('نسخة احتياطية GPOS'));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${L.tr('تعذر النسخ:')} $error')));
    }
  }

  Future<void> _restore() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('استعادة نسخة')),
        content: Text(L.tr('البيانات الحالية تنستبدل بالنسخة المختارة. بعدها سكّر التطبيق وافتحه من جديد. تكمل؟')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('استعادة'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Backup.restoreFrom(File(path));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('تمت الاستعادة، سكّر التطبيق وافتحه من جديد'))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${L.tr('تعذر الاستعادة:')} $error')));
    }
  }

  Future<void> _activate() async {
    final controller = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('تفعيل النسخة')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: L.tr('مفتاح التنشيط (GPOS-....)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(L.tr('تفعيل'))),
        ],
      ),
    );
    if (key == null || !mounted) return;
    final state = context.read<AppState>();
    final ok = await state.activateLicense(key);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? L.tr('تم التفعيل') : L.tr('المفتاح غير صحيح'))),
    );
    setState(() {});
  }

  Future<void> _save() async {
    final state = context.read<AppState>();
    await state.saveSetting('store_name', _store.text.trim());
    await state.saveSetting('receipt_footer', _footer.text.trim());
    await state.saveSetting(
      'wallets',
      _wallets.text
          .split(RegExp('[،,]'))
          .map((w) => w.trim())
          .where((w) => w.isNotEmpty)
          .join('|'),
    );
    await state.saveSetting('tax_enabled', _taxOn ? '1' : '0');
    await state.saveSetting('tax_rate', _taxRate.text.trim().isEmpty ? '0' : _taxRate.text.trim());
    await state.saveSetting('tax_included', _taxIncluded ? '1' : '0');
    await state.saveSetting('day_start_hour', _dayStart.text.trim().isEmpty ? '0' : _dayStart.text.trim());
    await state.saveSetting('owner_phone', _ownerPhone.text.trim());
    await state.saveSetting('driver_phone', _driverPhone.text.trim());
    await state.saveSetting('daily_summary_enabled', _dailySummary ? '1' : '0');
    await state.saveSetting('block_zero_stock', _blockZeroStock ? '1' : '0');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(L.tr('تم حفظ الإعدادات'))));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(title: Text(L.tr('الإعدادات'))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_user_outlined, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(state.licenseStatus.label,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                      TextButton(onPressed: _activate, child: Text(L.tr('تفعيل'))),
                    ],
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _backup,
                          icon: const Icon(Icons.backup_outlined, size: 18),
                          label: Text(L.tr('نسخة احتياطية')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _restore,
                          icon: const Icon(Icons.restore, size: 18),
                          label: Text(L.tr('استعادة')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(controller: _store, decoration: InputDecoration(labelText: L.tr('اسم المتجر'))),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _ownerPhone,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: L.tr('تلفون المالك (ملخص واتساب)'),
                      helperText: L.tr('اكتبه مع كود الدولة أو يبدأ بـ 0'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _driverPhone,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: L.tr('تلفون المندوب (طلبات التوصيل)'),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(L.tr('منع البيع عند صفر مخزون'),
                        style: const TextStyle(fontSize: 13)),
                    subtitle: Text(L.tr('تقدر تسمح لصنف معيّن من شاشة الصنف'),
                        style: const TextStyle(fontSize: 10.5)),
                    value: _blockZeroStock,
                    onChanged: (value) => setState(() => _blockZeroStock = value),
                    activeColor: context.gc.bar,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(L.tr('تنبيه ملخص اليوم الساعة 9 مساءً'),
                        style: const TextStyle(fontSize: 13)),
                    value: _dailySummary,
                    onChanged: (value) => setState(() => _dailySummary = value),
                    activeColor: context.gc.bar,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: state.appLocale,
                    decoration: InputDecoration(labelText: L.tr('اللغة / Language')),
                    items: [
                      DropdownMenuItem(value: 'ar', child: Text(L.tr('عربي'))),
                      const DropdownMenuItem(value: 'en', child: Text('English')),
                    ],
                    onChanged: (value) {
                      if (value != null) state.setAppLocale(value);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: state.themePalette,
                    decoration: InputDecoration(labelText: L.tr('الثيم')),
                    items: [
                      DropdownMenuItem(value: 'light', child: Text(L.tr('فاتح (رمل وأخضر)'))),
                      DropdownMenuItem(value: 'navy', child: Text(L.tr('كحلي'))),
                      DropdownMenuItem(value: 'emerald', child: Text(L.tr('زمردي'))),
                    ],
                    onChanged: (value) {
                      if (value != null) state.setThemePalette(value);
                    },
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(L.tr('تفعيل الضريبة'), style: const TextStyle(fontSize: 13)),
                    value: _taxOn,
                    onChanged: (value) => setState(() => _taxOn = value),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _taxRate,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: L.tr('نسبة الضريبة %')),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(L.tr('السعر شامل'), style: const TextStyle(fontSize: 12)),
                          value: _taxIncluded,
                          onChanged: (value) => setState(() => _taxIncluded = value),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _footer,
                    decoration: InputDecoration(labelText: L.tr('عبارة أسفل الفاتورة')),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _wallets,
                    decoration: InputDecoration(
                      labelText: L.tr('خدمات المحفظة (افصل بينها بفاصلة)'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _dayStart,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: L.tr('ساعة بداية اليوم (0-23)'),
                      helperText: L.tr('مثلاً 4 يعني اليوم يبدأ 4 الصبح'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _save, child: Text(L.tr('حفظ'))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.verified_user_outlined, color: context.gc.bar),
                  title: Text(L.tr('سجل التدقيق'), style: const TextStyle(fontSize: 13)),
                  subtitle: Text('${L.tr('آخر رقم:')} ${state.db.auditHeadSeq}',
                      style: const TextStyle(fontSize: 11)),
                  trailing: const Icon(Icons.chevron_left, color: AppColors.muted),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AuditScreen()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.info_outline, color: context.gc.bar),
                  title: Text(L.tr('إصدار التطبيق'), style: const TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '${BuildConfig.version}${BuildConfig.isReleaseBuild ? '' : L.tr(' · نسخة تجربة')}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout, color: AppColors.danger),
                  title: Text(L.tr('خروج'), style: const TextStyle(fontSize: 13)),
                  onTap: () => context.read<AppState>().logout(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
