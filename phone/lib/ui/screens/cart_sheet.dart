/// نافذة السلة: الأسعار، الخصم، نوع التسليم، والانتقال للدفع.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../core/pdf_documents.dart';
import '../../core/printer_setup.dart';
import '../../core/whatsapp.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import 'pay_gate_screen.dart';
import 'payment_result_screen.dart';
import '../../core/i18n.dart';

/// فتح لوحة السلة.
Future<void> showCartSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const CartSheet(),
  );
}

/// لوحة السلة وإتمام البيع.
class CartSheet extends StatefulWidget {
  const CartSheet({super.key});

  @override
  State<CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends State<CartSheet> {
  final _addressController = TextEditingController();
  final _discountController = TextEditingController();
  String? _error;
  late Future<List<Customer>> _customersFuture;

  @override
  void initState() {
    super.initState();
    _customersFuture = context.read<AppState>().customers.all();
  }

  @override
  void dispose() {
    _discountController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _addOpenLine(AppState state) async {
    final nameController = TextEditingController(text: L.tr('مبلغ حر'));
    final amountController = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('مبلغ حر')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: InputDecoration(labelText: L.tr('الوصف (خدمة، توصيل، طلب خاص)')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.tr('المبلغ (د.ل)')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(L.tr('أضف'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final amount = Money.parse(amountController.text.trim()) ?? 0;
    if (amount <= 0) return;
    state.addOpenLine(name: nameController.text, price: amount);
  }

  Future<bool> _confirmDiscount(AppState state) async {
    if (!state.discountNeedsApproval) return true;
    final controller = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(L.tr('الخصم يحتاج موافقة مدير')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${L.tr('خصمك')} ${Money.fmtCurrency(state.discount)} ${L.tr('أكبر من')} '
              '${state.staffMaxDiscountPercent.toStringAsFixed(0)}${L.tr('% من الفاتورة.')}',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              obscureText: true,
              decoration: InputDecoration(labelText: L.tr('رقم المدير')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: Text(L.tr('موافقة'))),
        ],
      ),
    );
    if (pin == null) return false;
    final allowed = await state.verifyAdminPin(pin);
    if (!mounted) return false;
    if (!allowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.tr('رقم المدير غير صحيح'))),
      );
      return false;
    }
    return true;
  }

  /// يعلّق السلة الحالية ويفتح سلة جديدة. ممكن يحصّل عربون مع التعليق.
  Future<void> _holdCart(BuildContext context, AppState state) async {
    final depositController = TextEditingController();
    final customer = state.cartCustomer;
    final deposit = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.tr('تعليق الفاتورة')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              customer == null
                  ? L.tr('عربون مدفوع الآن؟ (اختياري)')
                  : '${L.tr('عربون مدفوع الآن؟ (اختياري)')} · ${customer.name}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: depositController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.tr('مبلغ العربون (د.ل)'), isDense: true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(0),
            child: Text(L.tr('بدون عربون')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(
              Money.parse(depositController.text) ?? 0,
            ),
            child: Text(L.tr('تأكيد')),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    final held = await state.holdCurrentCart();
    if (!context.mounted || held == null) return;
    var message = '${L.tr('علّقت الفاتورة:')} ${held.label}';
    if ((deposit ?? 0) > 0) {
      try {
        await state.takeDeposit(
          amount: deposit!,
          customerId: customer?.id,
          customerName: customer?.name,
          heldId: held.id,
        );
        message = '$message · ${L.tr('عربون')} ${Money.fmtCurrency(deposit)}';
      } catch (error) {
        message = '$message · ${L.tr('تعذر تسجيل العربون:')} $error';
      }
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _payAndSave(AppState state) async {
    if (state.cart.isEmpty) return;
    if (!await _confirmDiscount(state)) return;
    if (!mounted) return;
    final result = await showPayGate(context);
    if (result == null || !mounted) return; // ألغى الكاشير — السلة تبقى كما هي
    setState(() => _error = null);
    try {
      final sale = await state.checkout(
        payMethod: result.method,
        paid: result.paid,
        change: result.change,
        customerId: result.customerId,
        giftCardId: result.giftCardId,
        pointsToRedeem: result.pointsToRedeem,
        payments: result.payments,
      );
      if (!mounted) return;
      // شاشة نتيجة الدفع أولاً: تأكيد واضح قبل أي طباعة.
      final outcome = await showPaymentResult(context, ok: true, sale: sale);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (outcome == PayOutcome.print) {
        await showDialog<void>(
          context: context,
          builder: (_) => ReceiptDialog(sale: sale, footer: state.receiptFooter),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final outcome = await showPaymentResult(
        context,
        ok: false,
        message: '${L.tr('تعذر إتمام البيع:')} $error',
      );
      if (!mounted) return;
      if (outcome == PayOutcome.retry) {
        await _payAndSave(state);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      decoration: BoxDecoration(
        color: context.gc.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // رأس اللوحة
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: context.gc.bar,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Row(
              children: [
                const Icon(Icons.receipt_long, color: Color(0xFFF3EAD7), size: 20),
                const SizedBox(width: 8),
                Text(
                  L.tr('السلة'),
                  style: const TextStyle(
                    color: Color(0xFFF3EAD7),
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Color(0xFFF3EAD7)),
                ),
              ],
            ),
          ),
          Flexible(
            child: state.cart.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(L.tr('السلة فاضية'), style: const TextStyle(color: AppColors.muted)),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: state.cart.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final line = state.cart[index];
                      return _CartRow(line: line);
                    },
                  ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(L.tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          Money.fmtCurrency(state.total),
                          maxLines: 1,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
                if (state.discount > 0)
                  Text(
                    '${L.tr('خصم')} ${Money.fmtCurrency(state.discount)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                if (state.availableDeposits.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final deposit in state.availableDeposits)
                        FilterChip(
                          label: Text(
                            '${L.tr('عربون')} ${Money.fmtCurrency(deposit.amount)}'
                            '${deposit.customerName == null ? '' : ' · ${deposit.customerName}'}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: state.depositIds.contains(deposit.id),
                          onSelected: (_) => state.toggleDeposit(deposit.id),
                        ),
                    ],
                  ),
                ],
                if (state.depositTotal > 0)
                  Row(
                    children: [
                      Text('${L.tr('عربون مخصوم')} -${Money.fmtCurrency(state.depositTotal)}',
                          style: const TextStyle(fontSize: 12, color: AppColors.success)),
                      const Spacer(),
                      Text(
                        '${L.tr('المطلوب')} '
                        '${Money.fmtCurrency((state.total - state.depositTotal).clamp(0, state.total))}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => _addOpenLine(state),
                    icon: const Icon(Icons.post_add, size: 18),
                    label: Text(L.tr('مبلغ حر (خدمة أو طلب خاص)')),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _discountController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: L.tr('خصم (د.ل)'),
                          isDense: true,
                        ),
                        onChanged: (value) => state.setDiscount(Money.parse(value) ?? 0),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final option in const [
                      ('none', 'فوري', Icons.bolt),
                      ('pickup', 'استلام لاحق', Icons.shopping_bag_outlined),
                      ('delivery', 'توصيل', Icons.delivery_dining),
                    ])
                      ChoiceChip(
                        avatar: Icon(option.$3, size: 16),
                        label: Text(option.$2, style: const TextStyle(fontSize: 11)),
                        selected: state.fulfillment == option.$1,
                        onSelected: (_) => state.setFulfillment(option.$1),
                      ),
                  ],
                ),
                if (state.fulfillment == 'delivery') ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: L.tr('أجور التوصيل (د.ل)'),
                        isDense: true,
                      ),
                      onChanged: (value) => state.setDeliveryFee(Money.parse(value) ?? 0),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(
                      controller: _addressController,
                      decoration: InputDecoration(
                        labelText: L.tr('عنوان التوصيل (يُرسل للمندوب)'),
                        isDense: true,
                      ),
                      onChanged: state.setDeliveryAddress,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                FutureBuilder<List<Customer>>(
                  future: _customersFuture,
                  builder: (context, snapshot) {
                    final customers = snapshot.data ?? const <Customer>[];
                    return DropdownButtonFormField<String>(
                      value: state.cartCustomer?.id,
                      decoration: InputDecoration(
                        labelText: L.tr('زبون (لقائمة السعر والنقاط)'),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(value: '', child: Text(L.tr('بدون زبون'))),
                        for (final customer in customers)
                          DropdownMenuItem(value: customer.id, child: Text(customer.name)),
                      ],
                      onChanged: (value) async {
                        if (value == null) return;
                        final customer = value.isEmpty
                            ? null
                            : customers.firstWhere((c) => c.id == value);
                        await state.setCartCustomer(customer);
                      },
                    );
                  },
                ),
                const SizedBox(height: 8),
                // اسم وهاتف الزبون لهذي الفاتورة (اختياري). الهاتف هو اللي
                // يفتح واتساب الزبون بالفاتورة جاهزة، وينحفظ في قائمة الزبائن.
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: state.cartCustomerName,
                        onChanged: (value) => state.setCartCustomerContact(name: value),
                        decoration: InputDecoration(
                          labelText: L.tr('اسم الزبون (اختياري)'),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        initialValue: state.cartCustomerPhone,
                        keyboardType: TextInputType.phone,
                        onChanged: (value) => state.setCartCustomerContact(phone: value),
                        decoration: InputDecoration(
                          labelText: L.tr('رقم الهاتف (للواتساب)'),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: FilledButton.icon(
                        onPressed: state.busy ? null : () => _payAndSave(state),
                        icon: const Icon(Icons.point_of_sale),
                        label: Text(state.busy
                            ? L.tr('جارٍ الحفظ...')
                            : '${L.tr('الدفع (')}'
                                '${Money.fmtCurrency((state.total - state.depositTotal).clamp(0, state.total))})'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: OutlinedButton.icon(
                        onPressed: state.cart.isEmpty ? null : () => _holdCart(context, state),
                        icon: const Icon(Icons.pause_circle_outline, size: 18),
                        label: Text(L.tr('علّق')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartRow extends StatelessWidget {
  const _CartRow({required this.line});

  final CartLine line;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text(
                  Money.fmtCurrency(line.price),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                if (line.note != null)
                  Text(
                    '${L.tr('ملاحظة:')} ${line.note}',
                    style: TextStyle(fontSize: 10, color: context.gc.accent),
                  ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => state.changeQty(line.productId, -1),
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
          Text(
            line.qty.toStringAsFixed(line.qty % 1 == 0 ? 0 : 1),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          ),
          IconButton(
            onPressed: () => state.changeQty(line.productId, 1),
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
          SizedBox(
            width: 78,
            child: Text(
              Money.fmt(line.lineTotal),
              textAlign: TextAlign.left,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// إيصال الفاتورة بعد إتمام البيع.
class ReceiptDialog extends StatelessWidget {
  const ReceiptDialog({super.key, required this.sale, required this.footer});

  final Sale sale;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('yyyy/MM/dd HH:mm').format(sale.dateTime);
    return AlertDialog(
      backgroundColor: context.gc.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Row(
        children: [
          const Icon(Icons.check_circle, color: AppColors.success),
          const SizedBox(width: 8),
          Text(L.tr('تم البيع'), style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${L.tr('فاتورة رقم')} ${sale.number} · $time',
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (sale.hasFulfillment)
              Text('${sale.fulfillmentLabel} · ${sale.fulfillmentStatusLabel}',
                  style: TextStyle(fontSize: 11, color: context.gc.accent)),
            if (sale.payments.length > 1)
              for (final entry in sale.payments.entries)
                Text('${entry.key}: ${Money.fmtCurrency(entry.value)}',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (sale.tax > 0)
              Text('${L.tr('منها ضريبة:')} ${Money.fmtCurrency(sale.tax)}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            if (sale.deliveryFee > 0)
              Text('${L.tr('أجور التوصيل:')} ${Money.fmtCurrency(sale.deliveryFee)}',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            const SizedBox(height: 8),
            for (final item in sale.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${item.name} × ${item.qty.toStringAsFixed(item.qty % 1 == 0 ? 0 : 1)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(Money.fmt(item.net), style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            const Divider(),
            Row(
              children: [
                Text(L.tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(Money.fmtCurrency(sale.total),
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ],
            ),
            if (sale.payMethod == 'كاش' && sale.change > 0)
              Row(
                children: [
                  Text(L.tr('الباقي'), style: const TextStyle(fontSize: 12)),
                  const Spacer(),
                  Text(Money.fmtCurrency(sale.change), style: const TextStyle(fontSize: 12)),
                ],
              ),
            const SizedBox(height: 10),
            Text(footer,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          ],
        ),
      ),
      actions: [
        _ReceiptPrinterBar(sale: sale, footer: footer),
        TextButton.icon(
          onPressed: () async {
            final state = context.read<AppState>();
            final shopName = state.settings['store_name'] ?? 'GPOS';
            String? phone;
            final customerId = sale.customerId;
            if (customerId != null) {
              try {
                final all = await state.customers.all();
                final match = all.where((customer) => customer.id == customerId);
                if (match.isNotEmpty) phone = match.first.phone;
              } catch (_) {
                phone = null;
              }
            }
            final ok = await WhatsApp.open(
              phone: phone,
              message: WhatsApp.invoiceText(
                shopName: shopName,
                number: sale.number,
                date: sale.dateTime,
                items: [
                  for (final item in sale.items)
                    (name: item.name, qty: item.qty, net: item.net),
                ],
                total: sale.total,
                payMethod: sale.payMethod,
                change: sale.change,
                depositUsed: sale.depositUsed,
                footer: footer,
              ),
            );
            if (!ok && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(L.tr('ما قدرنا نفتح واتساب على هذا الجهاز'))),
              );
            }
          },
          icon: const Icon(Icons.chat, size: 18),
          label: Text(L.tr('واتساب')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(L.tr('تم')),
        ),
      ],
    );
  }
}


/// سطر الطابعة في شاشة إتمام البيع: يبيّن الطابعة الحالية، ويسمح بتغييرها،
/// ويطبع على نفس الطابعة اللي اختارها الكاشير آخر مرة.
class _ReceiptPrinterBar extends StatelessWidget {
  const _ReceiptPrinterBar({required this.sale, required this.footer});

  final Sale sale;
  final String footer;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final saved = (state.settings[kPrinterSetting] ?? '').trim();
    final label = saved.isEmpty ? L.tr('نافذة طباعة النظام') : saved;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const Icon(Icons.print_outlined, size: 16, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${L.tr('الطابعة:')} $label',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                InkWell(
                  onTap: () async {
                    final picked = await pickPrinter(context, current: saved);
                    if (picked == null) return;
                    await state.saveSetting(kPrinterSetting, picked);
                  },
                  child: Text(
                    L.tr('تغيير الطابعة'),
                    style: TextStyle(fontSize: 10.5, color: context.gc.accent),
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () async {
              final customer = sale.customerId == null
                  ? null
                  : (await state.customers.all())
                      .where((item) => item.id == sale.customerId)
                      .cast<Customer?>()
                      .firstWhere((item) => item != null, orElse: () => null);
              final doc = await PdfDocuments.receipt(
                sale: sale,
                storeName: state.storeName,
                footer: footer,
                phone: state.settings['shop_phone'],
                address: state.settings['shop_address'],
                customerName: customer?.name,
                customerPhone: customer?.phone,
                deliveryAddress: sale.deliveryAddress,
              );
              await printOnSavedPrinter(
                printerName: saved,
                jobName: 'GPOS-receipt-${sale.number}',
                build: doc.save,
              );
            },
            icon: const Icon(Icons.print, size: 16),
            label: Text(L.tr('طباعة'), style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
