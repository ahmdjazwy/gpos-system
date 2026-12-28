import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../theme/app_theme.dart';
import '../../core/i18n.dart';

/// بطاقة سعر على شكل لافتة معلّقة: ثقب وخيط وسعر بخط واضح.
class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({required this.colors});

  final dynamic colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: colors.background,
      alignment: Alignment.center,
      child: const Icon(Icons.image_outlined, size: 20, color: AppColors.muted),
    );
  }
}

class PriceTagTile extends StatelessWidget {
  const PriceTagTile({
    super.key,
    required this.product,
    required this.onTap,
    this.onLongPress,
    this.qty = 0,
    this.onPlus,
    this.onMinus,
  });

  final Product product;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// الكمية اللي في السلة لهذا الصنف (صفر = مو في السلة).
  final double qty;
  final VoidCallback? onPlus;
  final VoidCallback? onMinus;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: context.gc.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: qty > 0 ? context.gc.accent : AppColors.line,
            width: qty > 0 ? 2 : 1,
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x1A241F14), offset: Offset(0, 2), blurRadius: 3),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // خيط اللافتة
            Container(height: 6, color: context.gc.bar),
            // صورة الصنف: تطلع لو محطوطة، وإلا مكانها بشكل مرتب.
            SizedBox(
              height: 58,
              child: product.imagePath != null && File(product.imagePath!).existsSync()
                  ? Image.file(
                      File(product.imagePath!),
                      fit: BoxFit.cover,
                      width: double.infinity,
                      errorBuilder: (_, __, ___) => _ImagePlaceholder(colors: context.gc),
                    )
                  : _ImagePlaceholder(colors: context.gc),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                      ),
                    ),
                    const Spacer(),
                    if (qty > 0)
                      Row(
                        children: [
                          _StepButton(icon: Icons.remove, onTap: onMinus),
                          Expanded(
                            child: Center(
                              child: Text(
                                qty.toStringAsFixed(qty % 1 == 0 ? 0 : 1),
                                maxLines: 1,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                          _StepButton(icon: Icons.add, onTap: onPlus),
                        ],
                      ),
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: context.gc.accent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                Money.fmt(product.price),
                                maxLines: 1,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (product.trackStock)
                          product.stock <= 0
                              ? Container(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    L.tr('خلص'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                )
                              : Flexible(
                                  child: Text(
                                    product.stock.toStringAsFixed(
                                        product.stock % 1 == 0 ? 0 : 1),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10, color: AppColors.muted),
                                  ),
                                ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// زر صغير لزيادة/نقصان الكمية على بطاقة الصنف في وضع التسوق.
class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 26,
        height: 24,
        decoration: BoxDecoration(
          color: context.gc.accent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 16, color: Colors.white),
      ),
    );
  }
}
