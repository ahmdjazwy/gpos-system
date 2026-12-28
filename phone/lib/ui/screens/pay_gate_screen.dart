/// شاشة الدفع: كاش، بطاقة، هدية، دين، أو دفع مقسّم، وبعدها يُسجَّل البيع.
library;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// نتيجة الدفع: ما اختاره الكاشير وأكّده قبل تسجيل البيع.
class PayResult {
  const PayResult({
    required this.method,
    required this.paid,
    required this.change,
    this.customerId,
    this.giftCardId,
    this.pointsToRedeem = 0,
    this.payments = const {},
  });

  final String method;
  final int paid;
  final int change;
  final String? customerId;
  final String? giftCardId;
  final double pointsToRedeem;
  /// تقسيم الدفع: طريقة الدفع → المبلغ (فاضية يعني دفعة واحدة).
  final Map<String, int> payments;
}

/// يفتح شاشة الدفع. ترجع null إذا ألغى الكاشير — والسلة تبقى كما هي.
Future<PayResult?> showPayGate(BuildContext context) {
  return Navigator.of(context).push<PayResult>(
    MaterialPageRoute(builder: (_) => const PayGateScreen(), fullscreenDialog: true),
  );
}

/// شاشة الدفع: لا يُسجَّل بيع إلا بعد تأكيدها.
class PayGateScreen extends StatefulWidget {
  const PayGateScreen({super.key});

  @override
  State<PayGateScreen> createState() => _PayGateScreenState();
}

class _PayGateScreenState extends State<PayGateScreen> {
  String _method = 'كاش';
  final _paidController = TextEditingController();
  final _giftCodeController = TextEditingController();
  final _pointsController = TextEditingController();
  String? _error;
  String? _failure;
  String? _customerId;
  GiftCard? _giftCard;
  String _splitFirst = 'كاش';
  String _splitSecond = 'بطاقة';
  final _splitFirstAmount = TextEditingController();
  late Future<List<Customer>> _customersFuture;

  @override
  void initState() {
    super.initState();
    _customersFuture = context.read<AppState>().customers.all();
  }

  @override
  void dispose() {
    _paidController.dispose();
    _giftCodeController.dispose();
    _pointsController.dispose();
    super.dispose();
  }

  int get _pointValue =>
      int.tryParse(context.read<AppState>().settings['loyalty_point_value_m'] ?? '10') ?? 10;

  /// النقاط اللي يدخلها الكاشير (لا تتجاوز رصيد الزبون ولا قيمة الفاتورة).
  double _pointsUsed(AppState state) {
    final customer = state.cartCustomer;
    if (customer == null) return 0;
    final wanted = double.tryParse(_pointsController.text.trim()) ?? 0;
    if (wanted <= 0) return 0;
    var use = wanted > customer.loyaltyPoints ? customer.loyaltyPoints : wanted;
    final maxValue = (use * _pointValue).round();
    if (maxValue > state.total) {
      use = _pointValue <= 0 ? 0 : state.total / _pointValue;
    }
    return use;
  }

  int _redeemValue(AppState state) => (_pointsUsed(state) * _pointValue).round();

  int _payable(AppState state) {
    final left = state.total - _redeemValue(state) - state.depositTotal;
    return left < 0 ? 0 : left;
  }

  int _received(AppState state) {
    final parsed = Money.parse(_paidController.text);
    return parsed ?? _payable(state);
  }

  Future<void> _lookupGift(AppState state) async {
    final code = _giftCodeController.text.trim();
    if (code.isEmpty) {
      setState(() => _error = L.tr('أدخل رقم البطاقة'));
      return;
    }
    final card = await state.giftCards.byCode(code);
    if (!mounted) return;
    if (card == null) {
      setState(() {
        _giftCard = null;
        _error = L.tr('ما فيه بطاقة بهذا الرقم');
      });
      return;
    }
    if (card.balance < _payable(state)) {
      setState(() {
        _giftCard = card;
        _error = '${L.tr('رصيد البطاقة')} ${Money.fmtCurrency(card.balance)} أقل من المطلوب';
      });
      return;
    }
    setState(() {
      _giftCard = card;
      _error = null;
    });
  }

  void _confirm(AppState state) {
    final total = _payable(state);
    final points = _pointsUsed(state);
    setState(() => _failure = null);
    if (_method == 'كاش') {
      final paid = _received(state);
      if (paid < total) {
        setState(() => _error = L.tr('المبلغ المستلم أقل من الإجمالي'));
        return;
      }
      Navigator.of(context).pop(PayResult(
        method: 'كاش',
        paid: paid,
        change: paid - total,
        pointsToRedeem: points,
        customerId: state.cartCustomer?.id,
      ));
      return;
    }
    if (_method == 'دين') {
      final customerId = _customerId ?? state.cartCustomer?.id;
      if (customerId == null) {
        setState(() => _error = L.tr('اختر الزبون للبيع بالدين'));
        return;
      }
      Navigator.of(context).pop(PayResult(
          method: 'دين', paid: 0, change: 0, customerId: customerId, pointsToRedeem: points));
      return;
    }
    if (_method == 'مقسّم') {
      final total = _payable(state);
      final first = Money.parse(_splitFirstAmount.text.trim()) ?? 0;
      if (first <= 0 || first >= total) {
        setState(() => _error = L.tr('أول دفعة لازم تكون أكبر من صفر وأقل من المطلوب'));
        return;
      }
      Navigator.of(context).pop(PayResult(
        method: 'مقسّم',
        paid: total,
        change: 0,
        pointsToRedeem: points,
        customerId: state.cartCustomer?.id,
        payments: {_splitFirst: first, _splitSecond: total - first},
      ));
      return;
    }
    if (_method == 'هدية') {
      if (_giftCard == null) {
        setState(() => _error = L.tr('أدخل رقم بطاقة الهدية وابحث عنها'));
        return;
      }
      Navigator.of(context).pop(PayResult(
        method: 'هدية',
        paid: total,
        change: 0,
        giftCardId: _giftCard!.id,
        pointsToRedeem: points,
      ));
      return;
    }
    Navigator.of(context).pop(
        PayResult(method: _method, paid: total, change: 0, pointsToRedeem: points));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final methods = <String>['كاش', 'بطاقة', ...state.wallets, 'هدية', 'دين', 'مقسّم'];

    return Scaffold(
      backgroundColor: context.gc.background,
      appBar: AppBar(
        backgroundColor: context.gc.bar,
        foregroundColor: const Color(0xFFF3EAD7),
        title: Text(L.tr('الدفع')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.gc.gold.withOpacity(0.5)),
            ),
            child: Row(
              children: [
                Text(L.tr('المطلوب'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      Money.fmtCurrency(_payable(state)),
                      maxLines: 1,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final method in methods)
                ChoiceChip(
                  label: Text(L.tr(method)),
                  selected: _method == method,
                  onSelected: (_) => setState(() {
                    _method = method;
                    _error = null;
                    _failure = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_method == 'كاش') ...[
            TextField(
              controller: _paidController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                labelText: L.tr('المبلغ المستلم'),
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              '${L.tr('الباقي:')} ${Money.fmtCurrency((_received(state) - _payable(state)).clamp(0, 1 << 40))}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
          if (state.cartCustomer != null && state.cartCustomer!.loyaltyPoints > 0) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _pointsController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                labelText: '${L.tr('نقاط الولاء (متاح')} ${state.cartCustomer!.loyaltyPoints.toStringAsFixed(2)}',
                border: const OutlineInputBorder(),
                suffixText: '${L.tr('خصم')} ${Money.fmtCurrency(_redeemValue(state))}',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          if (_method == 'هدية') ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _giftCodeController,
                    decoration: InputDecoration(
                      labelText: L.tr('رقم بطاقة الهدية'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => _lookupGift(state), child: Text(L.tr('بحث'))),
              ],
            ),
            if (_giftCard != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${L.tr('رصيد البطاقة:')} ${Money.fmtCurrency(_giftCard!.balance)}'),
              ),
          ],
          if (_method == 'مقسّم') ...[
            DropdownButtonFormField<String>(
              value: _splitFirst,
              decoration: InputDecoration(
                labelText: L.tr('الدفعة الأولى (طريقة)'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final method in ['كاش', 'بطاقة', ...state.wallets])
                  DropdownMenuItem(value: method, child: Text(L.tr(method))),
              ],
              onChanged: (value) => setState(() => _splitFirst = value ?? 'كاش'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _splitFirstAmount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                labelText: L.tr('مبلغ الدفعة الأولى'),
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _splitSecond,
              decoration: InputDecoration(
                labelText: L.tr('الدفعة الثانية (طريقة)'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final method in ['كاش', 'بطاقة', ...state.wallets])
                  DropdownMenuItem(value: method, child: Text(L.tr(method))),
              ],
              onChanged: (value) => setState(() => _splitSecond = value ?? 'بطاقة'),
            ),
            const SizedBox(height: 8),
            Text(
              '${L.tr('الباقي على الدفعة الثانية:')} ${Money.fmtCurrency((_payable(state) - (Money.parse(_splitFirstAmount.text.trim()) ?? 0)).clamp(0, 1 << 40))}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
          ],
          if (_method == 'دين') ...[
            FutureBuilder<List<Customer>>(
              future: _customersFuture,
              builder: (context, snapshot) {
                final customers = snapshot.data ?? const <Customer>[];
                return DropdownButtonFormField<String>(
                  value: _customerId,
                  decoration: InputDecoration(
                    labelText: L.tr('الزبون'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final customer in customers)
                      DropdownMenuItem(value: customer.id, child: Text(customer.name)),
                  ],
                  onChanged: (value) => setState(() => _customerId = value),
                );
              },
            ),
          ],
          if (_failure != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.gc.accent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: context.gc.accent),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_failure!, style: TextStyle(color: context.gc.accent))),
                  TextButton(
                    onPressed: () => setState(() {
                      _failure = null;
                      _error = null;
                    }),
                    child: Text(L.tr('إعادة المحاولة')),
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: context.gc.accent, fontWeight: FontWeight.w700)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => _confirm(state),
            style: FilledButton.styleFrom(
              backgroundColor: context.gc.bar,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: Text(L.tr('تأكيد الدفع وتسجيل البيع')),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => setState(() {
              _failure = L.tr('تم رفض الدفع — السلة محفوظة، جرّب مرة ثانية أو غيّر الطريقة');
            }),
            child: Text(L.tr('فشل الدفع')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(L.tr('رجوع للسلة')),
          ),
        ],
      ),
    );
  }
}
