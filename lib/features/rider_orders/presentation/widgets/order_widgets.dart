import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/locale_controller.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/bidi.dart';
import '../../../../core/widgets/app_widgets.dart';
import '../../../market/domain/entities/market_models.dart';
import '../../domain/entities/offer_and_trip.dart';
import '../../domain/entities/ride_request.dart';
import '../../domain/entities/service_category.dart';
import 'service_art.dart';

/// The four primary tabs — داخل المدينة • خارج المدينة • الشحن والنقل • طازة —
/// as one horizontal row of expressive illustrated icons. The vehicles that
/// belong to the active tab are revealed underneath by [ServiceItemStrip].
class ServiceCategoryTabs extends StatelessWidget {
  const ServiceCategoryTabs({
    super.key,
    required this.categories,
    required this.activeCode,
    required this.onSelected,
  });

  final List<ServiceCategory> categories;
  final String activeCode;
  final ValueChanged<ServiceCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const double gap = 10;
        final int count = categories.length;
        if (count == 0) return const SizedBox.shrink();
        final double slot = (constraints.maxWidth - gap * (count - 1)) / count;
        final double artSize = slot.clamp(44.0, 82.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int index = 0; index < count; index++) ...<Widget>[
              if (index > 0) const SizedBox(width: gap),
              Expanded(
                child: _CategoryTab(
                  category: categories[index],
                  selected: categories[index].code == activeCode,
                  artSize: artSize,
                  onTap: () => onSelected(categories[index]),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    required this.category,
    required this.selected,
    required this.artSize,
    required this.onTap,
  });

  final ServiceCategory category;
  final bool selected;
  final double artSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(26),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(25),
                border: Border.all(
                  color: selected ? AppColors.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ServiceArt(
                kind: ServiceArt.kindForCategory(category.code),
                size: artSize,
                selected: selected,
                radius: 22,
                settingsKey: category.code,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              category.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 11.5,
                height: 1.2,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? AppColors.primaryDark : theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              width: selected ? 22 : 0,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The vehicles/services that belong to the active tab, as a horizontal row of
/// illustrated cards — سكوتر • ملاكي • فان • الطرود • تروسيكل • ربع نقل … —
/// each one smaller than the primary tabs above.
class ServiceItemStrip extends StatelessWidget {
  const ServiceItemStrip({
    super.key,
    required this.items,
    required this.selectedKey,
    required this.onSelected,
  });

  final List<ServiceMenuItem> items;
  final String? selectedKey;
  final ValueChanged<ServiceMenuItem> onSelected;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 126,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(vertical: 2),
        itemCount: items.length,
        separatorBuilder: (_, __) => AppSpacing.w8,
        itemBuilder: (BuildContext context, int index) {
          final ServiceMenuItem item = items[index];
          return _ServiceItemCard(
            item: item,
            selected: item.key == selectedKey,
            onTap: () => onSelected(item),
          );
        },
      ),
    );
  }
}

class _ServiceItemCard extends StatelessWidget {
  const _ServiceItemCard({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ServiceMenuItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return SizedBox(
      width: 94,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            padding: const EdgeInsets.fromLTRB(7, 7, 7, 6),
            decoration: BoxDecoration(
              color: selected ? AppColors.primarySoft : theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? AppColors.primary : AppColors.border,
                width: selected ? 1.8 : 1,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: selected ? 0.03 : 0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    ServiceArt(
                      kind: ServiceArt.kindForItem(item),
                      size: 60,
                      radius: 17,
                      selected: selected,
                      settingsKey: item.key,
                    ),
                    if (selected)
                      Positioned(
                        top: -4,
                        right: -4,
                        child: Container(
                          width: 17,
                          height: 17,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.6),
                          ),
                          child: const Icon(Icons.check_rounded, size: 10, color: Colors.white),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.2,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? AppColors.primaryDark : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class LocationField extends StatelessWidget {
  const LocationField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.color,
    this.trailing,
  });

  final String label;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color color = this.color ?? AppColors.primary;
    return InkWell(
      borderRadius: AppRadius.smAll,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, size: 18, color: color),
            ),
            AppSpacing.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(label, style: theme.textTheme.labelSmall),
                  const SizedBox(height: 2),
                  Text(
                    value?.isNotEmpty == true ? ltrIsolate(value!) : 'اضغط لتحديد الموقع',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: value?.isNotEmpty == true
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            trailing ?? Icon(Icons.chevron_left_rounded, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Editable price with quick chips and the automatic suggestion.
class PriceEditor extends StatelessWidget {
  const PriceEditor({
    super.key,
    required this.suggested,
    required this.value,
    required this.quickPicks,
    required this.onChanged,
    this.minFare = 0,
    this.minPrice = 0,
    this.maxPrice = 0,
  });

  final double suggested;
  final double value;
  final List<double> quickPicks;
  final ValueChanged<double> onChanged;
  final double minFare;

  /// The admin's negotiation window around [suggested] (migration 0072). Both
  /// zero means "no window known": the field behaves as it always did and the
  /// database is the only thing that clamps.
  final double minPrice;
  final double maxPrice;

  bool get _bounded => minPrice > 0 && maxPrice > minPrice;

  String? _helper(BuildContext context) {
    if (_bounded) {
      return context.l10n.t('negotiationRange', <String, Object?>{
        'min': _fmt(minPrice),
        'max': _fmt(maxPrice),
      });
    }
    return minFare > 0 ? 'الحد الأدنى ${_fmt(minFare)} ج.م' : null;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('سعرك المقترح', style: theme.textTheme.titleSmall),
                  Text(
                    'تقدر تعدّله — الكباتن ممكن تقدّم عروضها',
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
            StatusBadge(
              label: 'المقترح ${_fmt(suggested)}',
              color: AppColors.primary,
              icon: Icons.auto_awesome_rounded,
            ),
          ],
        ),
        AppSpacing.h12,
        TextFormField(
          key: ValueKey<double>(value),
          initialValue: _fmt(value),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(color: AppColors.primaryDark),
          decoration: InputDecoration(
            suffixText: 'ج.م',
            helperText: _helper(context),
          ),
          onChanged: (String text) {
            final double? parsed = double.tryParse(text.replaceAll(',', ''));
            if (parsed != null) onChanged(parsed);
          },
        ),
        AppSpacing.h12,
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
                     children: quickPicks
              // A quick chip outside the admin's window would only be clamped
              // on the way to the database, so it is not offered at all.
              .where((double price) => !_bounded || (price >= minPrice && price <= maxPrice))
               .map(
                (double price) => ActionChip(
                  label: Text('${_fmt(price)} ج.م'),
                  onPressed: () => onChanged(price),
                  backgroundColor: price == value ? AppColors.primary : null,
                  labelStyle: theme.textTheme.labelMedium?.copyWith(
                    color: price == value ? Colors.white : theme.colorScheme.onSurface,
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

class OfferCard extends StatelessWidget {
  const OfferCard({
    super.key,
    required this.offer,
    required this.onAccept,
    required this.onReject,
    this.busy = false,
  });

  final DriverOffer offer;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String captainName = (offer.captainName ?? '').trim();
    return AppCard(
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  captainName.isEmpty ? 'ك' : captainName.characters.first,
                  style: theme.textTheme.titleMedium?.copyWith(color: AppColors.primaryDark),
                ),
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(captainName.isEmpty ? 'كابتن' : captainName, style: theme.textTheme.titleSmall),
                    Row(
                      children: <Widget>[
                        Icon(Icons.star_rounded, size: 14, color: AppColors.warning),
                        const SizedBox(width: 2),
                        Text(
                          '${offer.captainRating.toStringAsFixed(1)} • ${offer.captainTrips} رحلة',
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    '${offer.price.toStringAsFixed(0)} ج.م',
                    style: theme.textTheme.titleLarge?.copyWith(color: AppColors.primaryDark),
                  ),
                  Text('وصول ${offer.etaMinutes} د', style: theme.textTheme.labelSmall),
                ],
              ),
            ],
          ),
          if (offer.vehicleLabel != null) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.directions_car_rounded, size: 15, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    offer.vehicleLabel!,
                    style: theme.textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (offer.distanceKm > 0)
                  Text('${offer.distanceKm.toStringAsFixed(1)} كم', style: theme.textTheme.labelSmall),
              ],
            ),
          ],
          AppSpacing.h12,
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(onPressed: busy ? null : onReject, child: const Text('رفض')),
              ),
              AppSpacing.w12,
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: busy ? null : onAccept,
                  child: Text(busy ? '...' : 'قبول العرض'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Horizontal status timeline used on the tracking screen.
class TripTimeline extends StatelessWidget {
  const TripTimeline({super.key, required this.status});

  final TripStatus status;

  static const List<String> _labels = <String>[
    'تم القبول',
    'في الطريق',
    'وصل',
    'جاري التوصيل',
    'تم الوصول',
  ];

  @override
  Widget build(BuildContext context) {
    final int current = status.step;
    return Row(
      children: List<Widget>.generate(_labels.length, (int index) {
        final bool done = current >= index && current >= 0;
        final bool active = current == index;
        return Expanded(
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      height: 3,
                      color: index == 0
                          ? Colors.transparent
                          : (done ? AppColors.primary : Theme.of(context).dividerColor),
                    ),
                  ),
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: done ? AppColors.primary : Theme.of(context).colorScheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: done ? AppColors.primary : Theme.of(context).dividerColor,
                        width: 2,
                      ),
                    ),
                    child: done
                        ? const Icon(Icons.check_rounded, size: 11, color: Colors.white)
                        : null,
                  ),
                  Expanded(
                    child: Container(
                      height: 3,
                      color: index == _labels.length - 1
                          ? Colors.transparent
                          : (current > index ? AppColors.primary : Theme.of(context).dividerColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _labels[index],
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 9.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                      color: active ? AppColors.primaryDark : null,
                    ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

/// Small summary card for a market basket attached to a delivery request.
class MarketItemsSummary extends StatelessWidget {
  const MarketItemsSummary({super.key, required this.summary, this.deliveryFee});

  final String? summary;
  final double? deliveryFee;

  @override
  Widget build(BuildContext context) {
    if (summary == null) return const SizedBox.shrink();
    return AppCard(
      color: AppColors.primarySoft,
      borderColor: AppColors.primarySoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.shopping_basket_rounded, size: 18, color: AppColors.primaryDark),
              AppSpacing.w8,
              Text('طلب ماركت طازة', style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          AppSpacing.h8,
          Text(summary!, style: Theme.of(context).textTheme.bodySmall),
          if (deliveryFee != null) ...<Widget>[
            AppSpacing.h8,
            InfoRow(label: 'مصاريف التوصيل', value: '${deliveryFee!.toStringAsFixed(0)} ج.م'),
          ],
        ],
      ),
    );
  }
}

/// Reusable summary of a request for lists.
class RequestSummaryCard extends StatelessWidget {
  const RequestSummaryCard({
    super.key,
    required this.request,
    this.trailing,
    this.onTap,
  });

  final RideRequest request;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  request.serviceName.isNotEmpty ? request.serviceName : 'طلب توصيل',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              StatusBadge(
                label: request.status.label,
                color: _statusColor(request.status),
              ),
            ],
          ),
          AppSpacing.h8,
          _line(theme, Icons.radio_button_checked_rounded, request.pickup.address, AppColors.primary),
          if (request.dropoff != null)
            _line(theme, Icons.place_rounded, request.dropoff!.address, AppColors.danger),
          AppSpacing.h8,
          Row(
            children: <Widget>[
              Icon(Icons.route_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('${request.distanceKm.toStringAsFixed(1)} كم', style: theme.textTheme.labelSmall),
              AppSpacing.w12,
              Icon(Icons.payments_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                '${request.offeredPrice.toStringAsFixed(0)} ج.م',
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
        ],
      ),
    );
  }

  static Color _statusColor(RequestStatus status) => switch (status) {
        RequestStatus.completed => AppColors.accent,
        RequestStatus.cancelled => AppColors.danger,
        RequestStatus.inProgress => AppColors.info,
        RequestStatus.accepted => AppColors.primary,
        _ => AppColors.warning,
      };

  Widget _line(ThemeData theme, IconData icon, String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
}

/// Compact cart line used in the cart sheet and order summary.
class CartLineTile extends StatelessWidget {
  const CartLineTile({
    super.key,
    required this.line,
    required this.onIncrement,
    required this.onDecrement,
  });

  final CartLine line;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(line.product.name, style: theme.textTheme.bodyMedium),
                Text(
                  '${line.product.finalPrice.toStringAsFixed(0)} ج.م / ${line.product.unit}',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          _StepButton(icon: Icons.remove_rounded, onTap: onDecrement),
          SizedBox(
            width: 32,
            child: Text(
              '${line.qty}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
          ),
          _StepButton(icon: Icons.add_rounded, onTap: onIncrement),
          AppSpacing.w12,
          Text('${line.total.toStringAsFixed(0)} ج.م', style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 18, color: AppColors.primaryDark),
      ),
    );
  }
}
