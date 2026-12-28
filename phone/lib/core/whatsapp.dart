/// واتساب بدون أي API مدفوع: نفتح واتساب برسالة جاهزة والمستخدم يضغط "إرسال" بنفسه.
library;

import 'package:url_launcher/url_launcher.dart';

import 'money.dart';

class WhatsApp {
  const WhatsApp._();

  /// ينظّف الرقم ويضيف كود ليبيا 218 لو الرقم محلي (يبدأ بـ 0).
  static String normalize(String? raw) {
    if (raw == null) return '';
    var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.startsWith('218')) return digits;
    if (digits.startsWith('0')) return '218${digits.substring(1)}';
    if (digits.length <= 9) return '218$digits';
    return digits;
  }

  /// يفتح واتساب على رقم معيّن (أو شاشة الاختيار لو ما فيه رقم) برسالة جاهزة.
  /// يرجّع false لو ما قدر يفتح واتساب.
  static Future<bool> open({String? phone, required String message}) async {
    final number = normalize(phone);
    final base = number.isEmpty ? 'https://wa.me/?text=' : 'https://wa.me/$number?text=';
    final uri = Uri.parse('$base${Uri.encodeComponent(message)}');
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// نص فاتورة جاهز للإرسال.
  static String invoiceText({
    required String shopName,
    required int number,
    required DateTime date,
    required List<({String name, double qty, int net})> items,
    required int total,
    required String payMethod,
    int change = 0,
    int depositUsed = 0,
    String footer = '',
  }) {
    final buffer = StringBuffer();
    buffer.writeln('*$shopName*');
    buffer.writeln('فاتورة رقم $number');
    buffer.writeln('${date.day}/${date.month}/${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}');
    buffer.writeln('------------------------');
    for (final item in items) {
      final qty = item.qty % 1 == 0 ? item.qty.toStringAsFixed(0) : item.qty.toStringAsFixed(2);
      buffer.writeln('$qty × ${item.name} = ${Money.fmtCurrency(item.net)}');
    }
    buffer.writeln('------------------------');
    buffer.writeln('الإجمالي: ${Money.fmtCurrency(total)}');
    if (depositUsed > 0) {
      buffer.writeln('عربون مخصوم: ${Money.fmtCurrency(depositUsed)}');
    }
    buffer.writeln('الدفع: $payMethod');
    if (change > 0) buffer.writeln('الباقي: ${Money.fmtCurrency(change)}');
    if (footer.trim().isNotEmpty) {
      buffer.writeln();
      buffer.writeln(footer.trim());
    }
    return buffer.toString().trim();
  }

  /// نص تذكير دين.
  static String debtReminderText({
    required String shopName,
    required String customerName,
    required int balance,
    required int days,
    String? shopPhone,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('مرحباً $customerName،');
    buffer.writeln('عندك رصيد مستحق على $shopName بمبلغ ${Money.fmtCurrency(balance)}');
    if (days > 0) {
      buffer.writeln('أقدم فاتورة غير مسددة لها $days يوم.');
    }
    buffer.writeln('نرجو السداد لما يناسبك، وشكراً لتعاملك معنا.');
    if (shopPhone != null && shopPhone.trim().isNotEmpty) {
      buffer.writeln('للتواصل: ${shopPhone.trim()}');
    }
    return buffer.toString().trim();
  }

  /// نص رسالة المندوب عن طلب توصيل.
  static String driverOrderText({
    required String shopName,
    required int number,
    required String status,
    required int total,
    int deliveryFee = 0,
    String? customerName,
    String? customerPhone,
    String? address,
    String? note,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('*طلب توصيل من $shopName*');
    buffer.writeln('رقم الطلب: $number');
    buffer.writeln('الحالة: $status');
    if (customerName != null && customerName.trim().isNotEmpty) {
      buffer.writeln('الزبون: ${customerName.trim()}');
    }
    if (customerPhone != null && customerPhone.trim().isNotEmpty) {
      buffer.writeln('التلفون: ${customerPhone.trim()}');
    }
    if (address != null && address.trim().isNotEmpty) {
      buffer.writeln('العنوان: ${address.trim()}');
      buffer.writeln('الموقع: https://maps.google.com/?q=${Uri.encodeComponent(address.trim())}');
    }
    if (note != null && note.trim().isNotEmpty) {
      buffer.writeln('ملاحظة: ${note.trim()}');
    }
    buffer.writeln('المبلغ المطلوب: ${Money.fmtCurrency(total)}');
    if (deliveryFee > 0) {
      buffer.writeln('منها توصيل: ${Money.fmtCurrency(deliveryFee)}');
    }
    return buffer.toString().trim();
  }

  /// نص ملخص اليوم للمالك.
  static String dailySummaryText({
    required String shopName,
    required DateTime date,
    required int salesCount,
    required int revenue,
    required int profit,
    required int cashInDrawer,
    required int expenses,
    required int newDebts,
    required List<String> lowStock,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('*ملخص $shopName*');
    buffer.writeln('${date.day}/${date.month}/${date.year}');
    buffer.writeln('------------------------');
    buffer.writeln('عدد الفواتير: $salesCount');
    buffer.writeln('المبيعات: ${Money.fmtCurrency(revenue)}');
    buffer.writeln('الربح: ${Money.fmtCurrency(profit)}');
    buffer.writeln('الكاش في الدرج: ${Money.fmtCurrency(cashInDrawer)}');
    buffer.writeln('المصروفات: ${Money.fmtCurrency(expenses)}');
    buffer.writeln('ديون جديدة: ${Money.fmtCurrency(newDebts)}');
    if (lowStock.isNotEmpty) {
      buffer.writeln('------------------------');
      buffer.writeln('أصناف قربت تخلص:');
      for (final name in lowStock.take(10)) {
        buffer.writeln('• $name');
      }
    }
    return buffer.toString().trim();
  }
}
