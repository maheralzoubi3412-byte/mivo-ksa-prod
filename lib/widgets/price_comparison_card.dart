import 'package:flutter/material.dart';
import '../models/price_comparison.dart';
import '../theme/app_theme.dart';
import 'rico_surfaces.dart';
import '../utils/money.dart';

/// "وين أرخص جبنة؟" — المحلات القريبة اللي تبيع الصنف، الأرخص أولاً.
///
/// كل سطر يقول **شو الصنف بالضبط** عند هذا المحل (الاسم والوحدة، وسعره
/// بالكيلو إذا ذكر حجمه) لا السعر وحده: "جبنة" عند محل مثلثات بـ٢ وعند ثاني
/// شيدر كيلو بـ٦، وسعر بلا اسم يخلّي المقارنة تبان أوضح مما هي. وزر «اطلبه»
/// يحوّل الجواب لطلب بضغطة.
///
/// ولما يقارن أكثر من صنف، فوقها [baskets]: كم تكلّف القائمة كلها من محل
/// واحد، مع «اطلب الكل» — الطلب من محل واحد بالمرة، فهذا الجواب اللي ينطلب.
class PriceComparisonCard extends StatelessWidget {
  final List<PriceComparison> comparisons;

  /// ضغط «اطلبه» — null أثناء انشغال MIVO بتجهيز طلب سابق.
  final void Function(PriceOffer offer)? onOrder;

  /// سلّات المحل الواحد، الأحسن أولاً — فاضية لمقارنة صنف واحد.
  final List<BasketOption> baskets;

  /// كم يوفّر شراء كل صنف من أرخص محل عن أرخص سلّة كاملة (انظر
  /// [PriceComparisonResult.splitSaving]).
  final double? splitSaving;
  final int splitShopCount;

  /// ضغط «اطلب الكل» على سلّة محل.
  final void Function(BasketOption basket)? onOrderBasket;

  /// العرض أو السلّة الجاري تجهيز طلبها الآن (انظر [offerKey] و[basketKey]).
  final String? busyKey;

  const PriceComparisonCard({
    super.key,
    required this.comparisons,
    this.onOrder,
    this.baskets = const [],
    this.splitSaving,
    this.splitShopCount = 0,
    this.onOrderBasket,
    this.busyKey,
  });

  /// مفتاح عرض بعينه: نفس المحل قد يطلع بمقارنتين (جبنة وحليب).
  static String offerKey(PriceOffer offer) => '${offer.businessId}:${offer.productId}';

  static String basketKey(BasketOption basket) => 'basket:${basket.businessId}';

  @override
  Widget build(BuildContext context) {
    final titled = comparisons.length > 1;
    final idle = busyKey == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (baskets.isNotEmpty) ...[
          _BasketsBlock(
            baskets: baskets,
            splitSaving: splitSaving,
            splitShopCount: splitShopCount,
            onOrder: idle ? onOrderBasket : null,
            busyKey: busyKey,
          ),
          const SizedBox(height: 10),
        ],
        for (var i = 0; i < comparisons.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _ComparisonBlock(
            comparison: comparisons[i],
            titled: titled,
            onOrder: idle ? onOrder : null,
            busyKey: busyKey,
          ),
        ],
      ],
    );
  }
}

class _BlockHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? trailing;

  const _BlockHeader({required this.icon, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: RicoColors.surfaceSunken,
        border: Border(bottom: BorderSide(color: RicoColors.hairline)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: RicoColors.inkMuted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title, style: RicoText.labelStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (trailing != null)
            Text(trailing!, style: RicoText.caption.copyWith(color: RicoColors.inkMuted)),
        ],
      ),
    );
  }
}

/// زر «اطلبه»/«اطلب الكل»، أو مؤشر انتظار مكانه أثناء التجهيز.
class _OrderButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool primary;

  const _OrderButton({required this.label, required this.onPressed, required this.busy, this.primary = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: busy
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: RicoColors.primary),
                ),
              ),
            )
          : primary
              ? FilledButton.icon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.shopping_basket_rounded, size: 15),
                  label: Text(label),
                  style: FilledButton.styleFrom(
                    backgroundColor: RicoColors.primary,
                    foregroundColor: RicoColors.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.shopping_basket_rounded, size: 15),
                  label: Text(label),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: RicoColors.primary,
                    side: const BorderSide(color: RicoColors.primaryTintStrong),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                ),
    );
  }
}

String? _distanceLabel(int? meters) {
  if (meters == null) return null;
  return meters < 1000 ? '$meters م' : '${(meters / 1000).toStringAsFixed(1)} كم';
}

class _BasketsBlock extends StatelessWidget {
  final List<BasketOption> baskets;
  final double? splitSaving;
  final int splitShopCount;
  final void Function(BasketOption basket)? onOrder;
  final String? busyKey;

  const _BasketsBlock({
    required this.baskets,
    required this.splitSaving,
    required this.splitShopCount,
    required this.onOrder,
    required this.busyKey,
  });

  @override
  Widget build(BuildContext context) {
    final saving = splitSaving;
    final anyComplete = baskets.first.complete;
    return RicoCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BlockHeader(
            icon: Icons.shopping_cart_rounded,
            title: anyComplete ? 'قائمتك كاملة من محل واحد' : 'أكثر محل عنده من قائمتك',
          ),
          for (var i = 0; i < baskets.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: RicoColors.hairline),
            _BasketRow(
              basket: baskets[i],
              best: i == 0 && baskets[i].complete,
              onOrder: onOrder == null ? null : () => onOrder!(baskets[i]),
              busy: busyKey == PriceComparisonCard.basketKey(baskets[i]),
            ),
          ],
          if (saving != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: const BoxDecoration(
                color: RicoColors.goldTint,
                border: Border(top: BorderSide(color: RicoColors.hairline)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.alt_route_rounded, size: 15, color: RicoColors.goldInk),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'لو جبت كل صنف من أرخص محل توفّر ${priceLabel(saving)} زيادة، بس من $splitShopCount محلات.',
                      style: RicoText.caption.copyWith(color: RicoColors.goldInk),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BasketRow extends StatelessWidget {
  final BasketOption basket;
  final bool best;
  final VoidCallback? onOrder;
  final bool busy;

  const _BasketRow({required this.basket, required this.best, required this.onOrder, required this.busy});

  @override
  Widget build(BuildContext context) {
    final distance = _distanceLabel(basket.distanceMeters);
    final contents = basket.lines.map((l) => l.quantity > 1 ? '${l.quantity}× ${l.productName}' : l.productName).join('، ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(basket.businessName,
                          style: RicoText.labelStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    if (best) ...[
                      const SizedBox(width: 6),
                      const MetaChip(icon: Icons.verified_rounded, label: 'الأوفر', tone: RicoColors.primary),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  contents,
                  style: RicoText.caption.copyWith(color: RicoColors.inkBody),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (basket.missing.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    'ما عنده: ${basket.missing.join('، ')}',
                    style: RicoText.caption.copyWith(color: RicoColors.danger),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (distance != null) ...[
                  const SizedBox(height: 5),
                  MetaChip(icon: Icons.near_me_rounded, label: distance, filled: false),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                priceLabel(basket.total),
                style: RicoText.cardTitle.copyWith(color: best ? RicoColors.primaryDeep : RicoColors.ink),
              ),
              Text('المجموع', style: RicoText.caption.copyWith(color: RicoColors.inkFaint)),
              const SizedBox(height: 6),
              _OrderButton(
                label: basket.complete ? 'اطلب الكل' : 'اطلب الموجود',
                onPressed: onOrder,
                busy: busy,
                primary: best,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComparisonBlock extends StatefulWidget {
  final PriceComparison comparison;
  final bool titled;
  final void Function(PriceOffer offer)? onOrder;
  final String? busyKey;

  const _ComparisonBlock({required this.comparison, required this.titled, this.onOrder, this.busyKey});

  @override
  State<_ComparisonBlock> createState() => _ComparisonBlockState();
}

class _ComparisonBlockState extends State<_ComparisonBlock> {
  /// أول ثلاث محلات تكفي للجواب؛ الباقي بضغطة، فما تصير الفقاعة جدولاً طويلاً
  /// لما يقارن ثلاث أصناف بستة محلات لكل واحد.
  static const _folded = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final comparison = widget.comparison;
    final offers = comparison.offers;
    final savings = comparison.savings;
    // طيّ محل واحد بس ما بيوفّر إشي.
    final foldable = offers.length > _folded + 1;
    final shown = foldable && !_expanded ? offers.take(_folded).toList() : offers;
    final title = widget.titled || offers.isEmpty ? comparison.requested : 'أسعار ${comparison.requested} حولك';

    return RicoCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BlockHeader(
            icon: Icons.compare_arrows_rounded,
            title: comparison.quantity > 1 ? '$title (${comparison.quantity})' : title,
            trailing: offers.length > 1 ? '${offers.length} محلات' : null,
          ),
          if (offers.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'ما لقيت ${comparison.requested} عند المحلات القريبة منك 😕',
                style: RicoText.body.copyWith(color: RicoColors.inkMuted),
              ),
            )
          else
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0) const Divider(height: 1, thickness: 1, color: RicoColors.hairline),
              _OfferRow(
                offer: shown[i],
                cheapest: i == 0 && offers.length > 1,
                onOrder: widget.onOrder == null ? null : () => widget.onOrder!(shown[i]),
                busy: widget.busyKey == PriceComparisonCard.offerKey(shown[i]),
              ),
            ],
          if (foldable)
            InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: RicoColors.hairline))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _expanded ? 'أقل' : 'ورّني ${offers.length - _folded} محلات كمان',
                      style: RicoText.caption.copyWith(color: RicoColors.primary),
                    ),
                    Icon(
                      _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 18,
                      color: RicoColors.primary,
                    ),
                  ],
                ),
              ),
            ),
          if (savings != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: const BoxDecoration(
                color: RicoColors.primaryTint,
                border: Border(top: BorderSide(color: RicoColors.hairline)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.savings_rounded, size: 15, color: RicoColors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'من ${offers.first.businessName} توفّر ${priceLabel(savings)} عن الأغلى',
                      style: RicoText.caption.copyWith(color: RicoColors.primaryDeep),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _OfferRow extends StatelessWidget {
  final PriceOffer offer;
  final bool cheapest;
  final VoidCallback? onOrder;
  final bool busy;

  const _OfferRow({required this.offer, required this.cheapest, required this.onOrder, required this.busy});

  @override
  Widget build(BuildContext context) {
    final distance = offer.distanceLabel;
    final unit = offer.unit;
    final perUnit = offer.unitPriceLabel;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        offer.businessName,
                        style: RicoText.labelStrong,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (cheapest) ...[
                      const SizedBox(width: 6),
                      const MetaChip(icon: Icons.verified_rounded, label: 'الأرخص', tone: RicoColors.primary),
                    ],
                    if (offer.bestValue) ...[
                      const SizedBox(width: 6),
                      MetaChip(
                        icon: Icons.scale_rounded,
                        label: 'الأوفر بال${offer.unitPricePer ?? 'كيلو'}',
                        tone: RicoColors.goldInk,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  unit == null ? offer.productName : '${offer.productName} · $unit',
                  style: RicoText.caption.copyWith(color: RicoColors.inkBody),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (distance != null || perUnit != null) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      if (distance != null) MetaChip(icon: Icons.near_me_rounded, label: distance, filled: false),
                      if (perUnit != null) MetaChip(icon: Icons.scale_rounded, label: perUnit, filled: false),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                priceLabel(offer.finalPrice),
                style: RicoText.cardTitle.copyWith(color: cheapest ? RicoColors.primaryDeep : RicoColors.ink),
              ),
              if (offer.hasDiscount)
                Text(
                  priceLabel(offer.price),
                  style: RicoText.caption.copyWith(
                    color: RicoColors.inkFaint,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              const SizedBox(height: 6),
              _OrderButton(label: 'اطلبه', onPressed: onOrder, busy: busy),
            ],
          ),
        ],
      ),
    );
  }
}
