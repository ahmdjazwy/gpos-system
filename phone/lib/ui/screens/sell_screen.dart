/// شاشة البيع: بحث، أصناف، ومسح باركود.
library;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/barcodes.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme/app_theme.dart';
import '../shift_actions.dart';
import '../widgets/product_sheet.dart';
import '../widgets/day_pulse_card.dart';
import '../widgets/kilim_band.dart';
import '../widgets/price_tag_tile.dart';
import '../widgets/scan_sheet.dart';
import 'cart_sheet.dart';
import '../../core/i18n.dart';

/// شاشة البيع: البحث، الأقسام، شبكة الأصناف، وزر السلة.
class SellScreen extends StatelessWidget {
  const SellScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final products = state.visibleProducts;
    // كميات السلة لكل صنف عشان تظهر على البطاقة نفسها في وضع التسوق.
    final qtyByProduct = <String, double>{
      for (final line in state.cart) line.productId: line.qty,
    };
    final today = DateFormat('EEEE d MMMM', 'ar').format(DateTime.now());

    // الشريط تحت يجي بعد الشبكة (مو فوقها) عشان ما يغطي آخر صف أصناف.
    return Column(
      children: [
        Expanded(
          child: Column(
      children: [
        _HeroHeader(storeName: state.storeName, cashier: state.currentUser?.name ?? '', today: today),
        const KilimBand(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: state.setSearch,
                  decoration: InputDecoration(
                    hintText: L.tr('ابحث بالاسم أو الباركود'),
                    prefixIcon: const Icon(Icons.search, color: AppColors.muted),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 48,
                height: 46,
                child: FilledButton(
                  onPressed: () async {
                    final code = await scanBarcode(context);
                    if (code == null || !context.mounted) return;
                    await handleScannedCode(context, code);                  },
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Icon(Icons.qr_code_scanner),
                ),
              ),
            ],
          ),
        ),
        // نبض اليوم: أرقام سريعة قبل ما يبدأ البيع.
        DayPulseCard(key: ValueKey('pulse-${state.pulseToken}')),
        if (state.shoppingMode)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: context.gc.accent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.gc.accent.withOpacity(0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.shopping_cart_checkout, size: 16, color: context.gc.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      L.tr('وضع التسوق: عدّل الكمية من البطاقة بـ − و +'),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => state.setShoppingMode(false),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(L.tr('إنهاء'), style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _CategoryChip(
                label: L.tr('الكل'),
                selected: state.categoryFilter == null,
                onTap: () => state.setCategory(null),
              ),
              for (final category in state.categories)
                _CategoryChip(
                  label: category,
                  selected: state.categoryFilter == category,
                  onTap: () => state.setCategory(category),
                ),
            ],
          ),
        ),
        Expanded(
          child: products.isEmpty
              ? Center(
                  child: Text(L.tr('لا توجد أصناف مطابقة'), style: const TextStyle(color: AppColors.muted)),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.62,
                  ),
                  itemCount: products.length,
                  itemBuilder: (context, index) {
                    final product = products[index];
                    final qty = qtyByProduct[product.id] ?? 0;
                    return PriceTagTile(
                      product: product,
                      qty: qty,
                      onPlus: () => state.addProduct(product),
                      onMinus: () => state.changeQty(product.id, -1),
                      onTap: () => showProductSheet(
                        context,
                        product,
                        isAdmin: state.isAdmin,
                        onAdd: () => addToCart(context, product),
                      ),
                      // الضغطة المطوّلة تدخّل وضع التسوق وتضيف الصنف.
                      onLongPress: () {
                        state.addProduct(product);
                        state.setShoppingMode(true);
                      },
                    );
                  },
                ),
        ),
      ],
          ),
        ),
        // شريط السلة: يطلع من تحت أول ما يدخل صنف، ويوديك لإتمام الدفع.
        const CartBar(),
      ],
    );
  }
}

/// يتعامل مع كود الباركود الممسوح على شاشة البيع: يدوّر الصنف ويضيفه للسلة
/// (مو للمخزون). كود الميزان يحمل الوزن داخله.
Future<void> handleScannedCode(BuildContext context, String code) async {
                    final appState = context.read<AppState>();
                    // باركود الميزان: الوزن داخل الباركود.
                    final scale = Barcodes.parseScale(code);
                    if (scale != null) {
                      final byCode = appState.productList
                          .where((product) =>
                              (product.barcode ?? '').endsWith(scale.$1) ||
                              (product.barcode ?? '') == scale.$1)
                          .toList();
                      if (byCode.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${L.tr('ما في صنف بكود الميزان')} ${scale.$1}')),
                        );
                        return;
                      }
                      final scaleBlock = appState.addProduct(byCode.first, qty: scale.$2);
                      if (scaleBlock != null) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(scaleBlock)));
                      }
                      return;
                    }
                    final match = appState.productList
                        .where((product) => product.barcode == code)
                        .toList();
                    if (match.isEmpty) {
                      appState.setSearch(code);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${L.tr('ما في صنف بالباركود')} $code')),
                      );
                      return;
                    }
                    String? blocked;
                    if (match.first.byWeight) {
                      final kg = await askWeight(context, match.first);
                      if (kg == null || !context.mounted) return;
                      blocked = appState.addProduct(match.first, qty: kg);
                    } else {
                      blocked = appState.addProduct(match.first);
                    }
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(blocked ??
                            '${L.tr('أُضيف:')} ${match.first.name}'),
                      ),
                    );
}

/// يضيف الصنف للسلة: لو يُباع بالوزن يسأل الوزن أول.
Future<void> addToCart(BuildContext context, Product product) async {
  final state = context.read<AppState>();
  String? blocked;
  if (product.byWeight) {
    final weight = await askWeight(context, product);
    if (weight == null) return;
    blocked = state.addProduct(product, qty: weight);
  } else {
    blocked = state.addProduct(product);
  }
  if (!context.mounted) return;
  if (blocked != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(blocked)));
    return;
  }
  // تأكيد فوري: الصنف دخل، والعدد والإجمالي الجديد.
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      duration: const Duration(milliseconds: 1400),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.only(left: 12, right: 12, bottom: 84),
      content: Text(
        '${L.tr('أُضيف للسلة:')} ${product.name} · '
        '${L.tr('العدد')} ${state.cartCount.toStringAsFixed(state.cartCount % 1 == 0 ? 0 : 1)} · '
        '${Money.fmtCurrency(state.total)}',
      ),
    ));
}

/// يسأل عن الوزن بالكيلو لصنف يُباع بالوزن.
Future<double?> askWeight(BuildContext context, Product product) async {
  final controller = TextEditingController(text: '1.000');
  final result = await showDialog<double>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(product.name),
      content: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: L.tr('الوزن بالكيلو')),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(L.tr('إلغاء'))),
        FilledButton(
          onPressed: () => Navigator.pop(
              context, double.tryParse(controller.text.trim().replaceAll(',', '.'))),
          child: Text(L.tr('أضف')),
        ),
      ],
    ),
  );
  if (result == null || result <= 0) return null;
  return result;
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({required this.storeName, required this.cashier, required this.today});

  final String storeName;
  final String cashier;
  final String today;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final shiftOpen = state.activeShift != null;
    return Container(
      color: context.gc.bar,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  storeName,
                  style: const TextStyle(
                    color: Color(0xFFF3EAD7),
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$cashier · $today',
                  style: const TextStyle(color: Color(0xFFB7D3BD), fontSize: 11),
                ),
              ],
            ),
          ),
          if (state.heldCarts.isNotEmpty) ...[
            InkWell(
              onTap: () => showHeldCartsSheet(context),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF1B4A33),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.pause_circle_outline, size: 14, color: Color(0xFFB7D3BD)),
                    const SizedBox(width: 5),
                    Text(
                      '${L.tr('معلّقة')} ${state.heldCarts.length}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFB7D3BD),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          InkWell(
            onTap: () => showShiftSheet(context),
            borderRadius: BorderRadius.circular(20),
            child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: shiftOpen ? context.gc.gold : const Color(0xFF1B4A33),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  shiftOpen ? Icons.lock_open : Icons.lock_outline,
                  size: 14,
                  color: shiftOpen ? context.gc.barDark : const Color(0xFFB7D3BD),
                ),
                const SizedBox(width: 5),
                Text(
                  shiftOpen ? L.tr('وردية مفتوحة') : L.tr('لا وردية'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: shiftOpen ? context.gc.barDark : const Color(0xFFB7D3BD),
                  ),
                ),
              ],
            ),
          ),
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: context.gc.bar,
        backgroundColor: context.gc.surface,
        labelStyle: TextStyle(
          color: selected ? Colors.white : AppColors.ink,
          fontWeight: FontWeight.w700,
        ),
        side: const BorderSide(color: AppColors.line),
        showCheckmark: false,
      ),
    );
  }
}

/// شريط السلة العائم أسفل شاشة البيع.
class CartBar extends StatelessWidget {
  const CartBar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.cart.isEmpty) return const SizedBox.shrink();
    // خلفية صلبة تحت الشريط عشان يبان مركّب تحت، مو طايح فوق الأصناف.
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      elevation: 0,
      child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Material(
        color: context.gc.accent,
        borderRadius: BorderRadius.circular(12),
        elevation: 6,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showCartSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.shopping_basket_outlined, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  '${L.tr('السلة (')}${state.cartCount.toStringAsFixed(state.cartCount % 1 == 0 ? 0 : 1)})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const Spacer(),
                Text(
                  Money.fmtCurrency(state.total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// ورقة الفواتير المعلّقة: ترجع لفاتورة أو تحذفها.
Future<void> showHeldCartsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final state = sheetContext.watch<AppState>();
      final held = state.heldCarts;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(L.tr('الفواتير المعلّقة'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (held.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(L.tr('لا فواتير معلّقة'),
                      style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                )
              else
                for (final cart in held)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.pause_circle_outline),
                    title: Text(cart.label,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      '${cart.lines.length} ${L.tr('صنف')} · ${Money.fmtCurrency(cart.total)}'
                      '${cart.customerName == null ? '' : ' · ${cart.customerName}'}'
                      '${state.depositForHeld(cart.id) > 0 ? ' · ${L.tr('عربون')} ${Money.fmtCurrency(state.depositForHeld(cart.id))}' : ''}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: L.tr('تحصيل عربون'),
                          icon: const Icon(Icons.savings_outlined, size: 20),
                          onPressed: () async {
                            final controller = TextEditingController();
                            final amount = await showDialog<int>(
                              context: sheetContext,
                              builder: (dialogContext) => AlertDialog(
                                title: Text('${L.tr('تحصيل عربون')} · ${cart.label}'),
                                content: TextField(
                                  controller: controller,
                                  autofocus: true,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: L.tr('مبلغ العربون (د.ل)'),
                                    isDense: true,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.of(dialogContext).pop(0),
                                    child: Text(L.tr('إلغاء')),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.of(dialogContext)
                                        .pop(Money.parse(controller.text) ?? 0),
                                    child: Text(L.tr('تأكيد')),
                                  ),
                                ],
                              ),
                            );
                            if ((amount ?? 0) <= 0) return;
                            try {
                              await state.takeDeposit(
                                amount: amount!,
                                customerId: cart.customerId,
                                customerName: cart.customerName,
                                heldId: cart.id,
                              );
                            } catch (error) {
                              if (!sheetContext.mounted) return;
                              ScaffoldMessenger.of(sheetContext).showSnackBar(
                                SnackBar(
                                    content: Text('${L.tr('تعذر تسجيل العربون:')} $error')),
                              );
                            }
                          },
                        ),
                        IconButton(
                          tooltip: L.tr('احذف'),
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            await state.deleteHeldCart(cart.id);
                          },
                        ),
                      ],
                    ),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await state.resumeHeldCart(cart.id);
                      if (context.mounted) showCartSheet(context);
                    },
                  ),
            ],
          ),
        ),
      );
    },
  );
}
