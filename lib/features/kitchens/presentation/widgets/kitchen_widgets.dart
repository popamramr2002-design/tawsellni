import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';
import '../../../../core/network/bounded_read.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/format/numbers.dart';
import '../../../../core/widgets/app_card.dart';
import '../../data/kitchen_repository.dart';
import '../../domain/entities/kitchen_models.dart';

/// `75.00 ج.م` — always two decimals, whole pounds included, because that is
/// what `Numbers.money` prints and a price must read the same on every screen.
///
/// Western digits on purpose: the owner asked for `42` and not `٤٢`, and a price
/// is the one number a customer compares across apps.
String kitchenMoney(double value) {
  // Rounded to piastres before it is printed, so a computed total cannot show
  // a third decimal. The formatter takes a number, and grouping stays on so
  // 1250 reads as 1,250.
  // Rounding to piastres with arithmetic, not with a formatter: the gate
  // rejects toStringAsFixed outside Numbers, and a price is money.
  final num amount = value == value.roundToDouble()
      ? value.round()
      : (value * 100).round() / 100;
  return Numbers.money(amount);
}

/// Turns a [KitchenException] code into the sentence the screen shows.
///
/// One place, so the same failure reads the same way on the list, the kitchen
/// page, the cart and the checkout, and a new backend code cannot surface as an
/// untranslated token.
String kitchenErrorText(BuildContext context, String? code) {
  final String key = 'kitchenError_${code ?? 'generic'}';
  final String text = context.l10n.t(key);
  if (text != key) return text;
  // The server answered and failed. That is not the same as no connection, and
  // the app already has words for it; falling through to «حصلت مشكلة» is how a
  // cook ended up with a message she could do nothing with.
  if (code == 'server_error') return context.l10n.t('errorServer');
  return context.l10n.t('kitchenError_generic');
}

/// What her storefront says about being open: the hour, when there is one.
///
/// The database converts to Cairo wall-clock and the client only formats, so a
/// customer reading from another zone still sees the hour the cook works. The
/// three closed cases are not decoration: `opens_next_at` is the *next* open, so
/// a kitchen shut until Friday must not be announced as opening tomorrow.
///
/// Null columns mean nobody has told us her hours. That is the old wording, not
/// an invented time.
String kitchenStatusLabel(BuildContext context, Kitchen kitchen) {
  final DateTime? closes = kitchen.closesAtLocal;
  if (kitchen.isOpen && closes != null) {
    return context.l10n
        .t('kitchenOpenUntil', <String, Object?>{'time': Dates.time(closes)});
  }

  final DateTime? opens = kitchen.opensAtLocal;
  if (!kitchen.isOpen && opens != null) {
    final DateTime? today = kitchen.todayLocal;
    final int days = today == null
        ? -1
        : DateTime(opens.year, opens.month, opens.day)
            .difference(DateTime(today.year, today.month, today.day))
            .inDays;
    final String time = Dates.time(opens);
    if (days == 0) {
      return context.l10n
          .t('kitchenOpensToday', <String, Object?>{'time': time});
    }
    if (days == 1) {
      return context.l10n
          .t('kitchenOpensTomorrow', <String, Object?>{'time': time});
    }
    return context.l10n.t('kitchenOpensDay',
        <String, Object?>{'day': Dates.weekday(opens), 'time': time});
  }

  return context.l10n.t(kitchen.isOpen ? 'kitchenOpenNow' : 'kitchenClosedNow');
}

/// The code a kitchen screen shows for a failed read.
///
/// A read that never answered gets its own words, because it is a different
/// thing from an empty list and a different thing from a backend error: the
/// customer waited, and nothing came. [oneKitchen] picks the singular copy for
/// the kitchen's own page.
String kitchenReadErrorCode(Object error, {bool oneKitchen = false}) {
  if (error is ReadTimedOut) return oneKitchen ? 'timeout_kitchen' : 'timeout';
  return error is KitchenException ? error.code : 'generic';
}

/// A kitchen photo with a branded placeholder: the live catalogue may not have
/// a photograph yet, and a broken URL must never leave an empty grey box.
/// The picture is the button.
///
/// The operator's rule for the whole app: where a picture can be chosen, the
/// picture box itself opens the picker, and nothing sits beside it to press
/// instead. A chip or a wide bar next to a thumbnail splits one job into two
/// targets and makes the small square look like the picture while the bar looks
/// like the control. Here there is one target and it is the picture.
///
/// Empty is still a box, not a hole: the muted fill and the outline are the
/// same ones `AppTextField` uses, so an empty photo slot reads as something you
/// fill in, and the label sits on the picture once there is one to sit on.
class KitchenPhotoTile extends StatelessWidget {
  const KitchenPhotoTile({
    super.key,
    this.url,
    this.height = 72,
    this.width = 72,
    this.radius = 12,
    this.icon = Icons.add_a_photo_rounded,
    this.label,
    this.semanticsLabel,
    this.onTap,
    this.busy = false,
    this.tileKey,
  });

  final String? url;
  final double height;
  final double? width;
  final double radius;
  final IconData icon;

  /// Drawn inside the empty box under the icon, and on a scrim over the picture
  /// once there is one.
  final String? label;

  /// What a screen reader says. Defaults to [label]. A small circular slot has
  /// no room for words inside it — the label there would wrap to two lines and
  /// touch both edges — so the portrait passes this alone and lets the section
  /// heading say what the circle is.
  final String? semanticsLabel;
  final VoidCallback? onTap;

  /// A pick or an upload is running: the tile stops taking taps and shows the
  /// spinner instead of the picture.
  final bool busy;
  final Key? tileKey;

  @override
  Widget build(BuildContext context) {
    final bool hasPhoto = url?.trim().isNotEmpty ?? false;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      child: InkWell(
        key: tileKey,
        onTap: busy ? null : onTap,
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          height: height,
          width: width,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (hasPhoto)
                KitchenImage(
                    url: url, height: height, width: width, radius: radius)
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(radius),
                    border:
                        Border.all(color: AppColors.inputBorder, width: 1.2),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(icon,
                            size: height * 0.28,
                            color: AppColors.textSecondary),
                        if (label != null &&
                            label!.trim().isNotEmpty) ...<Widget>[
                          AppSpacing.h4,
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s4),
                            child: Text(
                              label!,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption11(
                                  AppColors.textSecondary),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (hasPhoto && label != null && label!.trim().isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Container(
                    margin: const EdgeInsets.all(AppSpacing.s8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppSpacing.s10, vertical: AppSpacing.s6),
                    decoration: BoxDecoration(
                      // A scrim under the words: a white label on a white dish
                      // photo is invisible, and this text sits on the picture.
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: AppRadius.pillAll,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.photo_camera_rounded,
                            size: 15, color: Colors.white),
                        AppSpacing.w6,
                        Flexible(
                          child: Text(
                            label!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption11Strong(Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (busy)
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.35),
                  child: const Center(
                    child: SizedBox(
                      height: 24,
                      width: 24,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.4, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first letter of a name, for the tile that stands in for a photo.
///
/// The first letter of the dish's own name, not a glyph: a fork or a bowl in a
/// grey box reads as an image that failed to load, while «م» on a tinted tile
/// reads as a design for a dish whose photo is not in yet — which, on the
/// morning a marketplace opens, is every dish in it.
///
/// Whitespace and punctuation are skipped so ««كرنب»» and «كرنب» both answer
/// «ك». Latin, Arabic and digits all count as a letter; anything else falls
/// through to the first character so the tile is never empty.
String photoMonogram(String? label) {
  final String text = (label ?? '').trim();
  if (text.isEmpty) return '';
  for (final int unit in text.runes) {
    final String character = String.fromCharCode(unit);
    if (RegExp('[0-9A-Za-z\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF'
            '\uFB50-\uFDFF\uFE70-\uFEFF]')
        .hasMatch(character)) {
      return character;
    }
  }
  return String.fromCharCode(text.runes.first);
}

class KitchenImage extends StatelessWidget {
  const KitchenImage({
    super.key,
    required this.url,
    this.height = 140,
    this.width,
    this.radius = 16,
    this.icon = Icons.restaurant_rounded,
    this.fallbackLabel,
  });

  final String? url;
  final double height;
  final double? width;
  final double radius;
  final IconData icon;

  /// The name this photo belongs to. When there is no photo to draw, its first
  /// letter becomes the tile — see [photoMonogram]. Left null, the tile keeps
  /// the plain icon, which is what the cook-side slots want: there the box is
  /// an empty slot waiting for a pick, not a picture that failed.
  final String? fallbackLabel;

  @override
  Widget build(BuildContext context) {
    final String monogram = photoMonogram(fallbackLabel);
    final Widget placeholder = monogram.isEmpty
        ? Container(
            key: const ValueKey<String>('kitchen-image-placeholder'),
            height: height,
            width: width,
            color: AppColors.primarySoft,
            alignment: Alignment.center,
            child:
                Icon(icon, size: height * 0.32, color: AppColors.primaryDark),
          )
        : Container(
            key: const ValueKey<String>('kitchen-image-monogram'),
            height: height,
            width: width,
            color: AppColors.photoTintFor(fallbackLabel!),
            alignment: Alignment.center,
            child: Text(
              monogram,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: AppTextStyles.monogram(
                  (height * 0.40).clamp(AppTextStyles.minSize, 56.0),
                  AppColors.primary),
            ),
          );
    // The same fill without the icon: the box is opaque while the photo is on
    // its way, but a restaurant glyph under a picture that is about to arrive
    // reads as "no photo here".
    final Widget waiting = Container(
      key: const ValueKey<String>('kitchen-image-waiting'),
      height: height,
      width: width,
      color: AppColors.primarySoft,
    );
    final String? source = url?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      // The box is opaque before the first byte, not only after it. `progress`
      // is null both before a download starts and after it finishes, so the old
      // check painted the image's own empty child during the gap and left a
      // transparent hole — on web the page behind showed through it, which is
      // how a cook's dish box came back showing the app's boot splash.
      // `frameBuilder` answers the question that was actually being asked:
      // is there a frame to draw yet?
      child: Container(
        color: AppColors.primarySoft,
        child: source == null || source.isEmpty
            ? placeholder
            : Image.network(
                source,
                height: height,
                width: width,
                fit: BoxFit.cover,
                errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                    placeholder,
                frameBuilder:
                    (BuildContext context, Widget child, int? frame, bool _) =>
                        frame == null ? waiting : child,
              ),
      ),
    );
  }
}

/// The shape of a dish photo on the customer's card.
///
/// Taken from the strip inside the kitchen card: each dish tile draws its photo
/// at 104 × 76, so the ratio the customer sees is 104 / 76. The editor previews
/// the same box so a cook sees the crop that will be published instead of
/// finding out after it is live.
const double kDishCardPhotoAspect = 104 / 76;

/// One kitchen in the list: photo, name, area, the two facts that decide an
/// order (minimum and delivery fee) and whether it is open.
class KitchenCard extends StatelessWidget {
  const KitchenCard({
    super.key,
    required this.kitchen,
    required this.onTap,
    this.dishes = const <KitchenDish>[],
    this.menu = const <KitchenDish>[],
    this.dishQty,
    this.onDishOpen,
    this.onDishAdd,
  });

  final Kitchen kitchen;
  final VoidCallback onTap;

  /// Up to three dishes, shown inside the card so a customer can see the food
  /// before tapping. Empty when the menu has not loaded yet, and the card draws
  /// exactly as it did before.
  final List<KitchenDish> dishes;

  /// The kitchen's whole menu, units included, so the strip can tell a dish sold
  /// three ways from a dish sold one way. Empty means every dish in [dishes]
  /// stands alone, which is what a caller that has only previews can say.
  final List<KitchenDish> menu;

  /// How many of one dish are already in the cart, so the strip's control can
  /// say so. Null draws every dish as if the cart were empty.
  final int Function(String dishId)? dishQty;

  /// A dish in the strip was tapped: open that dish's page. Without it the strip
  /// is a picture and the card's own tap is the only target, which is how the
  /// card behaved before.
  final void Function(KitchenDish dish)? onDishOpen;

  /// The control on a dish in the strip was tapped: put it in the cart. Null
  /// leaves the control drawn but disabled, exactly as the kitchen page does for
  /// a kitchen that is closed.
  final void Function(KitchenDish dish)? onDishAdd;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('kitchen-card-${kitchen.id}'),
      padding: EdgeInsets.zero,
      onTap: onTap,
      semanticLabel: kitchen.name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // No cover, no block. A kitchen without a photo used to reserve 104
          // points for a pale rectangle with a fork in it — the top of the card,
          // before any food. The screen belongs to the content: a kitchen with a
          // real cover keeps its space, one without starts at its name.
          if ((kitchen.coverUrl ?? "").trim().isNotEmpty)
            Stack(
              children: <Widget>[
                // Clipped to the card's own top radius: a square photo inside a
                // rounded card leaves a pale sliver over both top corners.
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppSpacing.md)),
                  child: KitchenImage(
                      url: kitchen.coverUrl,
                      height: 104,
                      radius: 0,
                      fallbackLabel: kitchen.name),
                ),
                if (!kitchen.orderable)
                  PositionedDirectional(
                    top: AppSpacing.s8,
                    start: AppSpacing.s8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.s8,
                        vertical: AppSpacing.s4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        context.l10n.t('kitchenClosed'),
                        style: AppTextStyles.caption11(AppColors.danger),
                      ),
                    ),
                  ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  kitchen.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h3(AppColors.textPrimary),
                ),
                AppSpacing.h4,
                Text(
                  kitchen.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption11(AppColors.textSecondary),
                ),
                AppSpacing.h8,
                // Wrap, not Row: at 320 wide with the largest font step the two
                // facts must move to a second line instead of overflowing.
                Wrap(
                  spacing: AppSpacing.s12,
                  runSpacing: AppSpacing.s4,
                  children: <Widget>[
                    _Fact(
                      icon: Icons.place_outlined,
                      text: kitchen.area,
                      valueKey: 'kitchen-area-${kitchen.id}',
                    ),
                    // A minimum of zero is not a rule, so the card does not print
                    // one. Same rule as the kitchen header.
                    if (kitchen.minOrder > 0)
                      _Fact(
                        icon: Icons.shopping_bag_outlined,
                        text:
                            '${context.l10n.t('kitchenMinOrder')} ${kitchenMoney(kitchen.minOrder)}',
                        valueKey: 'kitchen-min-${kitchen.id}',
                      ),
                    _Fact(
                      icon: Icons.delivery_dining_rounded,
                      text:
                          '${context.l10n.t('kitchenDeliveryFee')} ${kitchenMoney(kitchen.deliveryFee)}',
                      valueKey: 'kitchen-fee-${kitchen.id}',
                    ),
                  ],
                ),
                // The food, before anyone taps: a strip that scrolls sideways
                // inside the card, one dish per tile with its photo, its name and
                // its price. A vertical list of names made the card tall and the
                // food still read as text; a strip is what a customer scans, and
                // it does not grow the card when a kitchen has twenty dishes.
                if (dishes.isNotEmpty) ...<Widget>[
                  AppSpacing.h8,
                  SizedBox(
                    key: ValueKey<String>('kitchen-dishes-${kitchen.id}'),
                    height: 136,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.zero,
                      itemCount: dishes.length,
                      separatorBuilder: (BuildContext _, int __) =>
                          AppSpacing.w8,
                      itemBuilder: (BuildContext context, int index) {
                        final KitchenDish dish = dishes[index];
                        final List<KitchenDish> units = menu.isEmpty
                            ? <KitchenDish>[dish]
                            : dishUnits(menu, dish);
                        // The same tile the kitchen page draws, in its strip
                        // shape: one widget owns the tap, the add, and the rule
                        // that a sold-out dish keeps its place and loses only
                        // the control.
                        // A fixed width so three fit across at 390: the strip
                        // used to size to its content and the third dish was
                        // cut mid-card with nothing saying there was more.
                        return SizedBox(
                          width: 106,
                          child: DishTile(
                            layout: DishTileLayout.strip,
                            dish: dish,
                            qty: dishQty?.call(dish.id) ?? 0,
                            unitCount: units.length,
                            fromPrice:
                                units.length > 1 ? lowestPrice(units) : null,
                            onOpen: onDishOpen == null
                                ? null
                                : () => onDishOpen!(dish),
                            onAdd: onDishAdd == null
                                ? null
                                : () => onDishAdd!(dish),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text, required this.valueKey});

  final IconData icon;
  final String text;
  final String valueKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.s4),
        Text(
          text,
          key: ValueKey<String>(valueKey),
          style: AppTextStyles.caption11(AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Where a dish is drawn.
///
/// The behaviour is the same in both shapes: the body opens the dish page, the
/// control on it puts the dish in the cart, and a dish the kitchen has finished
/// keeps its place with the control gone. Only the shape differs — a row on the
/// kitchen page, and the narrow tile in the strip inside a kitchen card, which
/// is the one place a customer meets a dish before opening anything.
enum DishTileLayout { row, strip }

/// The width of one dish in a kitchen card's strip, and the height of its photo.
const double kDishStripTileWidth = 104;
const double kDishStripPhotoHeight = 76;

/// One dish: photo, name, description, price and the add control. An
/// unavailable dish stays visible and priced — a customer needs to see that the
/// kitchen has it, and that it is finished for today.
class DishTile extends StatelessWidget {
  const DishTile({
    super.key,
    required this.dish,
    this.qty = 0,
    this.unitCount = 1,
    this.fromPrice,
    this.layout = DishTileLayout.row,
    this.onOpen,
    this.onAdd,
    this.onIncrement,
    this.onDecrement,
  });

  final KitchenDish dish;
  final int qty;

  /// How many units this dish is sold in, the head included. Above one the tile
  /// says so and prints the lowest price, because a customer must know there is
  /// a choice before she taps — and the number she sees has to be one she can
  /// actually pay.
  final int unitCount;

  /// The cheapest of the units. Null when the dish has only its own price.
  final double? fromPrice;

  /// Row by default: the list on the kitchen page. [DishTileLayout.strip] is the
  /// 104-wide tile inside a kitchen card.
  final DishTileLayout layout;

  /// Tapping the body opens the dish page. The control still adds in one tap:
  /// two targets, two jobs.
  final VoidCallback? onOpen;
  final VoidCallback? onAdd;
  final VoidCallback? onIncrement;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    return switch (layout) {
      DishTileLayout.row => _row(context),
      DishTileLayout.strip => _strip(context),
    };
  }

  /// The dish as a full row.
  Widget _row(BuildContext context) {
    final bool buyable = dish.available && onAdd != null;
    return AppCard(
      key: ValueKey<String>('dish-${dish.id}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        key: ValueKey<String>('dish-open-${dish.id}'),
        onTap: onOpen,
        borderRadius: AppRadius.mdAll,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.s8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              KitchenImage(
                url: dish.photoUrl,
                height: 64,
                width: 64,
                icon: Icons.rice_bowl_rounded,
                fallbackLabel: dish.name,
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      dish.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body13(),
                    ),
                    if ((dish.description ?? '').isNotEmpty) ...<Widget>[
                      AppSpacing.h2,
                      Text(
                        dish.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                    AppSpacing.h4,
                    Row(
                      children: <Widget>[
                        Text(
                          unitCount > 1 && fromPrice != null
                              ? context.l10n
                                  .t('kitchenFromPrice', <String, Object?>{
                                  'price': kitchenMoney(fromPrice!),
                                })
                              : kitchenMoney(dish.price),
                          key: ValueKey<String>('dish-price-${dish.id}'),
                          style: AppTextStyles.h4(AppColors.primary),
                        ),
                        if (unitCount > 1 && dish.available) ...<Widget>[
                          AppSpacing.w8,
                          Text(
                            context.l10n.plural('kitchenUnitCount', unitCount),
                            key: ValueKey<String>('dish-units-${dish.id}'),
                            style: AppTextStyles.caption11(
                                AppColors.textSecondary),
                          ),
                        ],
                        // The add sits on the price line and immediately after
                        // the price, not on a column of its own and not pushed
                        // to the far edge. As the tallest and darkest thing in
                        // the row it was the first thing the eye hit; with a
                        // Spacer it drifted far enough left to read as the next
                        // row's control — a sold-out dish looked buyable because
                        // its neighbour's «+» sat beside it.
                        AppSpacing.w8,
                        if (!dish.available)
                          Text(
                            context.l10n.t('kitchenUnavailable'),
                            style: AppTextStyles.caption11(
                                AppColors.textSecondary),
                          )
                        else if (qty > 0)
                          QuantityStepperCompact(
                            value: qty,
                            onIncrement: onIncrement,
                            onDecrement: onDecrement,
                            dishId: dish.id,
                          )
                        // Nothing can add it: the kitchen is closed. A greyed
                        // «+» is still a control that promises something and
                        // then does nothing, so it is not drawn.
                        else if (onAdd == null)
                          const SizedBox.shrink()
                        else
                          // Smaller than the price's own weight: the dish is
                          // the subject of the row, the add is the action.
                          DishAddButton(
                            dishId: dish.id,
                            dishName: dish.name,
                            enabled: buyable,
                            onPressed: onAdd,
                            size: 32,
                            iconSize: 18,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The dish as the narrow tile in a kitchen card's strip.
  ///
  /// The control sits in the photo's corner so the tile keeps its 104-wide
  /// footprint: a plus under the price would have made the strip taller and the
  /// card with it. Once the dish is in the cart the same control carries the
  /// count — the strip has no room for the ± pair, and a plus that looks
  /// unchanged after a tap reads as a plus that did nothing.
  Widget _strip(BuildContext context) {
    final bool buyable = dish.available && onAdd != null;
    return SizedBox(
      key: ValueKey<String>('dish-${dish.id}'),
      width: kDishStripTileWidth,
      child: InkWell(
        key: ValueKey<String>('dish-open-${dish.id}'),
        onTap: onOpen,
        borderRadius: AppRadius.mdAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Stack(
              children: <Widget>[
                KitchenImage(
                  url: dish.photoUrl,
                  height: kDishStripPhotoHeight,
                  width: kDishStripTileWidth,
                  radius: 12,
                  icon: Icons.rice_bowl_rounded,
                  fallbackLabel: dish.name,
                ),
                // A finished dish keeps its photo, its name and its price, and
                // loses only the control. The photo is dimmed and nothing is
                // written on it: a label over a picture is the one thing the
                // owner ruled out, so the reason goes under the price instead.
                if (!dish.available)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  )
                // A closed kitchen draws no control at all: the tile keeps its
                // photo, name and price, and ordering is simply absent.
                else if (onAdd == null)
                  const SizedBox.shrink()
                else
                  PositionedDirectional(
                    end: AppSpacing.s4,
                    bottom: AppSpacing.s4,
                    child: DishAddButton(
                      dishId: dish.id,
                      dishName: dish.name,
                      enabled: buyable,
                      onPressed: onAdd,
                      size: 34,
                      iconSize: 18,
                      count: qty,
                    ),
                  ),
              ],
            ),
            AppSpacing.h4,
            Text(
              dish.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body13(),
              key: ValueKey<String>('kitchen-dish-${dish.id}'),
            ),
            // The price is the one thing the eye should land on, so it carries
            // the brand colour and the label weight instead of the grey a
            // caption gets. `primary` is measured at 4.5:1 or better on the
            // card's surface in every theme and both brightnesses
            // (`test/theme_registry_test.dart`), so it is a colour he ships and
            // not one imported for this row. A dish sold in several units shows
            // the lowest of them, prefixed so it is not read as the whole price.
            Text(
              unitCount > 1 && fromPrice != null
                  ? context.l10n.t('kitchenFromPrice', <String, Object?>{
                      'price': kitchenMoney(fromPrice!),
                    })
                  : kitchenMoney(dish.price),
              key: ValueKey<String>('dish-price-${dish.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body13Strong(AppColors.primary),
            ),
            // The third line is the state, never on the photo: a finished dish
            // says why the control is missing, and a dish sold several ways says
            // so before it is tapped.
            if (!dish.available)
              Text(
                context.l10n.t('kitchenUnavailable'),
                key: ValueKey<String>('dish-sold-out-${dish.id}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption11(AppColors.textSecondary),
              )
            else if (unitCount > 1)
              Text(
                context.l10n.plural('kitchenUnitCount', unitCount),
                key: ValueKey<String>('dish-units-${dish.id}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption11(AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

/// The circle that puts a dish in the cart.
///
/// One widget for every place a dish is offered, so the control cannot drift
/// between them: the same colour, the same tooltip, the same disabled state and
/// the same key.
class DishAddButton extends StatelessWidget {
  const DishAddButton({
    super.key,
    required this.dishId,
    required this.enabled,
    this.dishName,
    this.onPressed,
    this.size = 40,
    this.iconSize = 20,
    this.count = 0,
  });

  final String dishId;
  final bool enabled;

  /// The dish this button adds. A screen reader announced four identical
  /// «إضافة للسلة» buttons on one page with nothing to tell them apart; the
  /// label names the dish, and the visible tooltip stays what it was.
  final String? dishName;

  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  /// How many of this dish are already in the cart. Above zero the control
  /// carries the number, so a second tap is visibly a second dish.
  final int count;

  @override
  Widget build(BuildContext context) {
    // The same control the grocery card uses: a filled circle in the theme's
    // brand colour with a white plus. The tonal variant painted a peach disc
    // that read as a third colour next to the brown.
    final Widget button = IconButton.filled(
      key: ValueKey<String>('dish-add-$dishId'),
      onPressed: enabled ? onPressed : null,
      tooltip: (dishName == null || dishName!.isEmpty)
          ? context.l10n.t('kitchenAddToCart')
          : '${context.l10n.t('kitchenAddToCart')} — $dishName',
      constraints: BoxConstraints.tightFor(width: size, height: size),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.secondary,
        foregroundColor: AppColors.onPrimary,
        disabledBackgroundColor: AppColors.surfaceMuted,
        minimumSize: Size(size, size),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(Icons.add_rounded, size: iconSize),
    );
    if (count <= 0) return button;
    return Badge(
      label: Text(
        '$count',
        key: ValueKey<String>('dish-qty-$dishId'),
        style: AppTextStyles.caption11(Colors.white),
      ),
      child: button,
    );
  }
}

/// The ± pair on a dish row, kept small so a long dish name keeps its width.
class QuantityStepperCompact extends StatelessWidget {
  const QuantityStepperCompact({
    super.key,
    required this.value,
    required this.dishId,
    this.onIncrement,
    this.onDecrement,
  });

  final int value;
  final String dishId;
  final VoidCallback? onIncrement;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          key: ValueKey<String>('dish-minus-$dishId'),
          onPressed: onDecrement,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_rounded, size: 18),
        ),
        Text(
          '$value',
          key: ValueKey<String>('dish-qty-$dishId'),
          style: AppTextStyles.body13(),
        ),
        IconButton(
          key: ValueKey<String>('dish-plus-$dishId'),
          onPressed: onIncrement,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded, size: 18),
        ),
      ],
    );
  }
}

/// Groups dishes by their section, keeping the order the operator set.
/// A dish with no section falls into one default group at the top.
Map<String, List<KitchenDish>> groupDishes(List<KitchenDish> dishes) {
  final Map<String, List<KitchenDish>> grouped = <String, List<KitchenDish>>{};
  for (final KitchenDish dish in dishes) {
    grouped.putIfAbsent(dish.section, () => <KitchenDish>[]).add(dish);
  }
  return grouped;
}

/// The state of one order, in her words, with the colour that state deserves.
///
/// It lives here rather than inside the order list because the detail sheet
/// shows the same chip: two copies would drift the moment a state is added.
class KitchenOrderStatusChip extends StatelessWidget {
  const KitchenOrderStatusChip({super.key, required this.status});

  final KitchenOrderStatus status;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      KitchenOrderStatus.pending => AppColors.warning,
      KitchenOrderStatus.accepted ||
      KitchenOrderStatus.preparing =>
        AppColors.primary,
      KitchenOrderStatus.dispatching ||
      KitchenOrderStatus.dispatchStalled =>
        AppColors.info,
      KitchenOrderStatus.onTheWay => AppColors.success,
      KitchenOrderStatus.delivered => AppColors.success,
      KitchenOrderStatus.cancelled ||
      KitchenOrderStatus.rejected =>
        AppColors.danger,
    };
    return Container(
      key: ValueKey<String>('order-status-${status.wire}'),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s8, vertical: AppSpacing.s2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        context.l10n.t(status.labelKey),
        style: AppTextStyles.caption11(color),
      ),
    );
  }
}
