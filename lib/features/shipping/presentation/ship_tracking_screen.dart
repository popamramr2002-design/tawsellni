import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/confirmation_dialog.dart';
import '../../../core/widgets/rating_stars.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/trip_timeline.dart';
import '../domain/entities/shipment_models.dart';
import '../providers/shipment_providers.dart';
import 'widgets/ship_map.dart';
import 'widgets/ship_status_badge.dart';

/// `/ship/tracking/:id` — live shipment, checkpoints, carrier and proof.
///
/// The checkpoint list is tier-aware: an `intra` parcel shows three steps, a
/// freight shipment shows all six (`pending → … → delivered`).
class ShipTrackingScreen extends ConsumerStatefulWidget {
  const ShipTrackingScreen({super.key, required this.shipmentId});

  static const String screenKey = 'ship-tracking-screen';

  final String shipmentId;

  @override
  ConsumerState<ShipTrackingScreen> createState() => _ShipTrackingScreenState();
}

class _ShipTrackingScreenState extends ConsumerState<ShipTrackingScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    // Live: realtime stream when `realtime_enabled` is on, 3-second poll
    // otherwise or after a channel error (DEBT-013).
    final AsyncValue<Shipment?> async = ref.watch(shipmentLiveProvider(widget.shipmentId));

    return Scaffold(
      key: const ValueKey<String>(ShipTrackingScreen.screenKey),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('تتبع الشحنة'),
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      body: SafeArea(
        child: async.when(
          loading: () => const LoadingSkeleton(itemCount: 4, height: 88),
          error: (Object error, _) => ErrorState(
            message: 'تعذّر تحميل الشحنة.',
            onRetry: () => ref.invalidate(shipmentLiveProvider(widget.shipmentId)),
          ),
          data: (Shipment? shipment) {
            if (shipment == null) {
              return const EmptyState(
                title: 'لا توجد شحنة بهذا المعرّف',
                message: 'قد تكون أُلغيت أو تم تسليمها.',
                icon: Icons.local_shipping_outlined,
              );
            }
            return _body(shipment);
          },
        ),
      ),
    );
  }

  Widget _body(Shipment shipment) {
    return ListView(
      padding: AppSpacing.page,
      children: <Widget>[
        ShipMap(from: shipment.from, to: shipment.to, carrier: shipment.carrier, height: 240),
        AppSpacing.h16,
        _ContactsCard(shipment: shipment),
        AppSpacing.h16,
        AppCard(
          semanticLabel: 'حالة الشحنة',
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shipment.vehicleLabel.isEmpty ? 'شحنة' : shipment.vehicleLabel,
                      style: AppTextStyles.h4(AppColors.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    ShipStatusBadge(
                      shipment.status,
                      key: const ValueKey<String>('ship-status'),
                    ),
                  ],
                ),
              ),
              Text(
                '${shipment.price.toStringAsFixed(0)} ج',
                key: const ValueKey<String>('ship-price'),
                style: AppTextStyles.h2(AppColors.primaryDeep),
              ),
            ],
          ),
        ),
        if (shipment.isScheduled) ...<Widget>[
          AppSpacing.h12,
          AppCard(
            key: const ValueKey<String>('ship-scheduled'),
            semanticLabel: 'موعد الاستلام المجدول',
            child: Row(
              children: <Widget>[
                Icon(Icons.event_rounded, size: 18, color: AppColors.primary),
                AppSpacing.w12,
                Text(
                  'موعد الاستلام: ${_dateTime(shipment.scheduledAt)}',
                  style: AppTextStyles.body13(AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ],
        if (shipment.carrier != null) ...<Widget>[
          AppSpacing.h16,
          _CarrierCard(shipment: shipment),
        ],
        AppSpacing.h16,
        AppCard(
          semanticLabel: 'مراحل الشحنة',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('مراحل الشحنة', style: AppTextStyles.h4(AppColors.textPrimary)),
              AppSpacing.h12,
              TripTimeline(
                key: const ValueKey<String>('ship-timeline'),
                steps: _steps(shipment),
              ),
            ],
          ),
        ),
        if (shipment.hasProof) ...<Widget>[
          AppSpacing.h16,
          _ProofCard(shipment: shipment),
        ],
        AppSpacing.h16,
        SecondaryButton(
          key: const ValueKey<String>('ship-support'),
          label: 'تواصل مع الدعم',
          icon: Icons.support_agent_rounded,
          onPressed: () => GoRouter.of(context)
              .push<void>(AppRoutes.support)
              .then<void>((void _) {}),
        ),
        if (shipment.canCancel) ...<Widget>[
          AppSpacing.h8,
          SecondaryButton(
            key: const ValueKey<String>('ship-cancel'),
            label: 'إلغاء الشحنة',
            icon: Icons.close_rounded,
            onPressed: _busy ? null : () => _cancel(shipment),
          ),
        ],
        const SizedBox(height: 40),
      ],
    );
  }

  List<TripTimelineStep> _steps(Shipment shipment) {
    final int index = shipment.stepIndex;
    return <TripTimelineStep>[
      for (int i = 0; i < shipment.timeline.length; i++)
        TripTimelineStep(
          label: shipment.timeline[i].label,
          subtitle: shipment.timeline[i].description,
          time: _time(shipment.timeOf(shipment.timeline[i])),
          done: index > i || shipment.status == ShipmentStatus.delivered,
          active: index == i && shipment.status != ShipmentStatus.delivered,
        ),
    ];
  }

  String? _time(DateTime? value) {
    if (value == null) return null;
    final String hh = value.hour.toString().padLeft(2, '0');
    final String mm = value.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _dateTime(DateTime? value) {
    if (value == null) return '—';
    final String day = value.day.toString().padLeft(2, '0');
    final String month = value.month.toString().padLeft(2, '0');
    return '$day/$month/${value.year} — ${_time(value)}';
  }

  Future<void> _cancel(Shipment shipment) async {
    final bool ok = await ConfirmationDialog.show(
      context,
      title: 'إلغاء الشحنة',
      message: 'هل تريد إلغاء الشحنة؟ قد تُحتسب رسوم إلغاء بعد استلام الناقل.',
      confirmLabel: 'نعم، ألغِ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(shipmentRepositoryProvider)
          .cancelShipment(shipment.id, reason: 'ألغى العميل');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('ship-cancel-done'),
          content: Text('تم إلغاء الشحنة'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _ContactsCard extends StatelessWidget {
  const _ContactsCard({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final bool hasSender = shipment.senderName.isNotEmpty || shipment.senderPhone.isNotEmpty;
    final bool hasRecipient =
        shipment.recipientName.isNotEmpty || shipment.recipientPhone.isNotEmpty;
    final bool hasAddress = shipment.building.isNotEmpty ||
        shipment.apartment.isNotEmpty ||
        shipment.floor.isNotEmpty ||
        shipment.deliveryNotes.isNotEmpty;
    if (!hasSender && !hasRecipient && !hasAddress) return const SizedBox.shrink();
    return AppCard(
      key: const ValueKey<String>('ship-contacts-card'),
      semanticLabel: 'بيانات التسليم للكابتن',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('بيانات التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
          AppSpacing.h8,
          if (hasSender) ...<Widget>[
            Text('المرسل', style: AppTextStyles.h4(AppColors.textPrimary)),
            if (shipment.senderName.isNotEmpty)
              Text(shipment.senderName, style: AppTextStyles.body13(AppColors.textSecondary)),
            if (shipment.senderPhone.isNotEmpty)
              _PhoneRow(phone: shipment.senderPhone, id: 'sender'),
            AppSpacing.h8,
          ],
          if (hasRecipient) ...<Widget>[
            Text('المستلم', style: AppTextStyles.h4(AppColors.textPrimary)),
            if (shipment.recipientName.isNotEmpty)
              Text(shipment.recipientName, style: AppTextStyles.body13(AppColors.textSecondary)),
            if (shipment.recipientPhone.isNotEmpty)
              _PhoneRow(phone: shipment.recipientPhone, id: 'recipient'),
            AppSpacing.h8,
          ],
          Text('عنوان التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
          Text(
            <String>[
              if (shipment.building.isNotEmpty) 'مبنى ${shipment.building}',
              if (shipment.floor.isNotEmpty) 'دور ${shipment.floor}',
              if (shipment.apartment.isNotEmpty) 'شقة ${shipment.apartment}',
            ].join(' • '),
            style: AppTextStyles.body13(AppColors.textSecondary),
          ),
          if (shipment.deliveryNotes.isNotEmpty) ...<Widget>[
            AppSpacing.h4,
            Text(shipment.deliveryNotes, style: AppTextStyles.caption11(AppColors.textTertiary)),
          ],
        ],
      ),
    );
  }
}

/// The captain's quick actions for a delivery contact: call or WhatsApp.
class _PhoneRow extends StatelessWidget {
  const _PhoneRow({required this.phone, required this.id});

  final String phone;
  final String id;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: ValueKey<String>('ship-$id-actions'),
      children: <Widget>[
        Expanded(
          child: Text(phone, style: AppTextStyles.body13(AppColors.textSecondary)),
        ),
        IconButton.filledTonal(
          key: ValueKey<String>('ship-$id-call'),
          tooltip: 'اتصال',
          onPressed: () => launchUrl(Uri.parse('tel:$phone')),
          icon: const Icon(Icons.call_rounded, size: 18),
        ),
        AppSpacing.w8,
        IconButton.filledTonal(
          key: ValueKey<String>('ship-$id-whatsapp'),
          tooltip: 'واتساب',
          onPressed: () => launchUrl(Uri.parse('https://wa.me/$phone')),
          icon: const Icon(Icons.chat_rounded, size: 18),
        ),
      ],
    );
  }
}

class _CarrierCard extends StatelessWidget {
  const _CarrierCard({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final ShipmentCarrier carrier = shipment.carrier!;
    return AppCard(
      key: const ValueKey<String>('ship-carrier-card'),
      semanticLabel: 'بيانات الناقل ${carrier.name}',
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.primarySoft,
                backgroundImage:
                    carrier.photoUrl == null ? null : NetworkImage(carrier.photoUrl!),
                child: carrier.photoUrl == null
                    ? Text(
                        carrier.name.characters.first,
                        style: AppTextStyles.h3(AppColors.primaryDeep),
                      )
                    : null,
              ),
              AppSpacing.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      carrier.name,
                      style: AppTextStyles.h4(AppColors.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      children: <Widget>[
                        RatingStars(rating: carrier.rating, size: 14),
                        AppSpacing.w4,
                        Text(
                          carrier.rating.toStringAsFixed(1),
                          style: AppTextStyles.caption11(AppColors.textSecondary),
                        ),
                        AppSpacing.w8,
                        Text('ناقل معتمد', style: AppTextStyles.micro9(AppColors.textTertiary)),
                      ],
                    ),
                  ],
                ),
              ),
              if (carrier.phone.isNotEmpty)
                IconButton(
                  key: const ValueKey<String>('ship-call'),
                  tooltip: 'اتصال بالناقل',
                  onPressed: () => _call(carrier.phone),
                  icon: Icon(Icons.call_rounded, color: AppColors.primary),
                ),
            ],
          ),
          if (carrier.vehicleLine.isNotEmpty) ...<Widget>[
            AppSpacing.h8,
            Row(
              children: <Widget>[
                Icon(Icons.local_shipping_rounded, size: 16, color: AppColors.textSecondary),
                AppSpacing.w8,
                Expanded(
                  child: Text(
                    carrier.vehicleLine,
                    style: AppTextStyles.caption11(AppColors.textPrimary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _call(String phone) async {
    final Uri uri = Uri(scheme: 'tel', path: phone);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }
}

class _ProofCard extends StatelessWidget {
  const _ProofCard({required this.shipment});

  final Shipment shipment;

  @override
  Widget build(BuildContext context) {
    final String? photo = shipment.proofPhotoUrl;
    return AppCard(
      key: const ValueKey<String>('ship-proof-card'),
      semanticLabel: 'إثبات التسليم',
      color: AppColors.success.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.verified_rounded, size: 18, color: AppColors.success),
              AppSpacing.w8,
              Text('إثبات التسليم', style: AppTextStyles.h4(AppColors.textPrimary)),
            ],
          ),
          AppSpacing.h12,
          Container(
            key: const ValueKey<String>('ship-proof-photo'),
            height: 120,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.mdAll,
              border: Border.all(color: AppColors.border),
            ),
            child: photo != null && photo.startsWith('http')
                ? Image.network(photo, fit: BoxFit.cover)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.photo_camera_rounded, size: 30, color: AppColors.textTertiary),
                      const SizedBox(height: 6),
                      Text(
                        'صورة الشحنة عند التسليم',
                        style: AppTextStyles.caption11(AppColors.textSecondary),
                      ),
                    ],
                  ),
          ),
          if (shipment.requiresSignature) ...<Widget>[
            AppSpacing.h8,
            Container(
              key: const ValueKey<String>('ship-proof-signature'),
              height: 64,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
              alignment: AlignmentDirectional.centerStart,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: <Widget>[
                  Icon(Icons.draw_rounded, size: 20, color: AppColors.textSecondary),
                  AppSpacing.w8,
                  Expanded(
                    child: Text(
                      shipment.proofSignatureUrl == null
                          ? 'توقيع المستلم'
                          : 'توقيع المستلم محفوظ مع الشحنة',
                      style: AppTextStyles.caption11(AppColors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
