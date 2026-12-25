# بيوت الإعدادات

مولّد من `admin/scripts/verify-setting-readers.mjs --write`. متعدّلش بإيدك.

| المفتاح | الحالة | القارئ |
| --- | --- | --- |
| `theme` | مقروء | lib/core/debug/unknown_values_banner.dart<br>lib/core/observability/error_boundary.dart |
| `service_art` | مقروء | lib/core/router/shells.dart<br>lib/features/admin/data/admin_catalogue.dart |
| `number_system` | مقروء | lib/core/format/numbers.dart |
| `booking_rules` | مقروء | lib/features/home/presentation/home_screen.dart<br>lib/features/rider_orders/data/booking_rules.dart |
| `market_zones` | مقروء | lib/core/config/app_config.dart<br>lib/features/grocery/domain/entities/cart_model.dart<br>supabase/migrations/20270124_one_source_of_truth.sql |
| `ride_zones` | مقروء | lib/core/logic/tier_detector.dart<br>lib/core/widgets/tier_badge.dart |
| `vehicle_options` | مقروء | lib/features/admin/data/admin_catalogue.dart<br>lib/features/admin/data/admin_repository.dart<br>supabase/migrations/0071_server_owns_fare.sql |
| `vehicle_details` | مقروء | lib/features/admin/data/admin_catalogue.dart<br>lib/features/admin/presentation/screens/admin_settings_screen.dart |
| `commission_rides` | مقروء | lib/core/config/app_config.dart<br>lib/core/settings/app_settings.dart<br>supabase/migrations/20270124_one_source_of_truth.sql<br>supabase/prepared/20270144_panel_prices.sql |
| `commission_delivery` | مقروء | lib/core/settings/app_settings.dart |
| `commission_craftsman` | مقروء | lib/core/settings/app_settings.dart |
| `commission_tutoring` | مقروء | lib/core/settings/app_settings.dart |
| `commission_food` | مقروء | lib/core/settings/app_settings.dart |
| `base_fare` | مقروء | lib/core/settings/app_settings.dart<br>lib/features/rider_orders/data/orders_repository.dart<br>supabase/APPLY_ALL.sql<br>supabase/migrations/0001_schema.sql |
| `price_per_km` | مقروء | lib/core/settings/app_settings.dart |
| `price_per_min` | مقروء | lib/core/settings/app_settings.dart |
| `min_fare` | مقروء | lib/core/settings/app_settings.dart<br>lib/features/rider_orders/data/orders_repository.dart<br>supabase/APPLY_ALL.sql<br>supabase/migrations/0001_schema.sql |
| `peak_multiplier` | مقروء | lib/core/settings/app_settings.dart |
| `peak_start_hour` | مقروء | lib/core/settings/app_settings.dart |
| `peak_end_hour` | مقروء | lib/core/settings/app_settings.dart |
| `vehicle_class_multiplier` | مقروء | lib/core/settings/app_settings.dart |
| `free_cancel_minutes` | مقروء | lib/core/settings/app_settings.dart |
| `cancel_fee` | مقروء | lib/core/settings/app_settings.dart |
| `wait_at_door_minutes` | مقروء | lib/core/settings/app_settings.dart |
| `captain_ready_minutes_before` | مقروء | lib/core/settings/app_settings.dart |
| `request_expiry_sweep_minutes` | مقروء | supabase/migrations/20270174_expiry_sweep_cadence.sql |
| `request_expiry_last_sweep_at` | مقروء | supabase/migrations/20270174_expiry_sweep_cadence.sql |
| `request_expiry_minutes` | مقروء | supabase/migrations/20270173_expire_stale_requests.sql |
| `offer_countdown_seconds` | مقروء | lib/core/settings/app_settings.dart |
| `redistribution_count` | مقروء | lib/core/settings/app_settings.dart |
| `max_dispatch_distance_km` | مقروء | lib/core/settings/app_settings.dart |
| `captain_location_validity_seconds` | مقروء | lib/core/settings/app_settings.dart |
| `min_rating_to_receive` | مقروء | lib/core/settings/app_settings.dart |
| `insurance_required` | مقروء | lib/core/settings/app_settings.dart |
| `insurance_min_trips` | مقروء | lib/core/settings/app_settings.dart |
| `insurance_paid_by` | مقروء | lib/core/settings/app_settings.dart |
| `deposit_pct` | لا قارئ — رقم قديم اتغيّر مكانه: الحساب بيقرا kitchen_deposit_percent. | — |
| `deposit_min` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270230_kitchen_deposit.sql |
| `deposit_max` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270230_kitchen_deposit.sql |
| `payment_mode_rides` | مقروء | lib/core/settings/app_settings.dart |
| `payment_mode_delivery` | مقروء | lib/core/settings/app_settings.dart |
| `payment_mode_craftsman` | مقروء | lib/core/settings/app_settings.dart |
| `payment_mode_tutoring` | مقروء | lib/core/settings/app_settings.dart |
| `payment_mode_food` | مقروء | lib/core/settings/app_settings.dart |
| `min_withdrawal` | مقروء | lib/core/settings/app_settings.dart<br>lib/features/wallet/data/wallet_repository.dart<br>supabase/migrations/20270204_request_withdrawal.sql |
| `max_withdrawal_daily` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270204_request_withdrawal.sql |
| `payout_delay_days` | مقروء | lib/core/settings/app_settings.dart |
| `food_delivery_minutes` | مقروء | lib/core/settings/app_settings.dart |
| `default_lessons` | مقروء | lib/core/settings/app_settings.dart |
| `refund_policy_no_show` | مقروء | lib/core/settings/app_settings.dart |
| `use_new_shells` | مقروء | lib/core/config/feature_flags.dart<br>lib/core/router/app_router.dart |
| `safety_panel_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/safety/screens/ride_safety_entry_screen.dart |
| `realtime_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/core/realtime/poll_fallback.dart |
| `card_payments_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/rider_orders/data/order_submission.dart |
| `tier_logic_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `payment_selector_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/grocery/presentation/checkout_screen.dart |
| `font_customization_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `ride_booking_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/core/router/step2_routes.dart |
| `ride_tracking_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `ride_chat_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `ride_rating_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `ship_booking_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/shipping/presentation/shipping_booking_screen.dart |
| `ship_tracking_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `grocery_tracking_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/grocery/presentation/checkout_screen.dart |
| `grocery_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/grocery/data/supabase_grocery_repository.dart |
| `school_parent_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/school/presentation/absence_report_screen.dart |
| `school_tracking_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `school_captain_enabled` | مقروء | lib/core/config/feature_flags.dart<br>lib/features/school/presentation/captain_school_trip_screen.dart |
| `captain_pin_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_trip_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_vehicle_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_stats_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_withdraw_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_dashboard_enabled` | مقروء | lib/core/config/feature_flags.dart |
| `captain_cash_in_hand_cap` | مقروء | lib/features/wallet/domain/entities/wallet_models.dart<br>supabase/migrations/20270220_kitchen_cash_collection.sql |
| `captain_min_wallet_balance` | مقروء | lib/core/settings/app_settings.dart |
| `captain_cash_block_balance` | مقروء | supabase/migrations/20270220_kitchen_cash_collection.sql |
| `captain_cash_settle_hour` | مقروء | supabase/migrations/20270220_kitchen_cash_collection.sql |
| `captain_cash_warning_balance` | مقروء | supabase/migrations/20270220_kitchen_cash_collection.sql |
| `captain_alert_nudge_minutes` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270254_captain_request_nudge.sql |
| `captain_alert_repeat_seconds` | مقروء | lib/core/settings/app_settings.dart<br>lib/features/captain/presentation/captain_dashboard_screen.dart |
| `delivery_max_km` | مقروء | supabase/migrations/20270202_delivery_max_km.sql |
| `delivery_pricing` | مقروء | supabase/migrations/20270201_delivery_pricing.sql |
| `kitchen_deposit_min` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270230_kitchen_deposit.sql |
| `kitchen_deposit_max` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270230_kitchen_deposit.sql |
| `kitchen_deposit_percent` | مقروء | lib/core/settings/app_settings.dart<br>supabase/migrations/20270230_kitchen_deposit.sql |
| `kitchen_prep_default_minutes` | مقروء | supabase/migrations/20270215_kitchen_prep_time.sql |
| `kitchen_dispatch_hook_url` | مقروء | supabase/migrations/20270108_kitchen_dispatch.sql |
| `kitchen_dispatch_timeout_minutes` | مقروء | supabase/migrations/20270108_kitchen_dispatch.sql |
| `kitchen_health_certificate_days` | مقروء | supabase/migrations/20270219_kitchen_health_certificate_deadline.sql |
| `kitchen_payment_percentages` | مقروء | supabase/migrations/20270216_kitchen_partial_payment.sql |
| `service_fees` | مقروء | lib/core/settings/service_fees.dart<br>lib/features/grocery/domain/entities/cart_model.dart<br>supabase/migrations/20270124_one_source_of_truth.sql<br>supabase/migrations/20270199_service_fees_row.sql |
| `shipment_payment_grace_minutes` | مقروء | supabase/APPLY_ALL.sql<br>supabase/migrations/0054_shipment_auction.sql |
| `shipment_auto_assign_deadline_minutes` | لا قارئ — التطبيق شايل الرقم جواه (٥) ومش بيقرا الصف ده. | — |
| `shipment_platform_fee_percent` | مقروء | supabase/APPLY_ALL.sql |
| `general` | مقروء | lib/features/kitchens/presentation/cook_menu_screen.dart |
| `system_state` | لا قارئ — التطبيق مش بيقرا system_state؛ «صيانة» هنا مش بتوقف حاجة. | — |
| `launch_phase` | لا قارئ — محفوظ للتاريخ؛ الإظهار بيتحكم فيه من صفحة الخدمات. | — |
| `payments` | مقروء | lib/core/config/feature_flags.dart<br>lib/core/demo/demo_store.dart<br>supabase/APPLY_ALL.sql<br>supabase/migrations/0059_rider_wallet_debit.sql |
| `notifications` | مقروء | lib/core/deeplink/deep_link_handler.dart<br>lib/core/demo/demo_store.dart<br>supabase/APPLY_ALL.sql |
| `manual_otp_enabled` | مقروء | lib/features/auth/data/auth_repository.dart |
| `vehicle_min_years` | مقروء | lib/features/docs/presentation/onboarding_flow_screen.dart |
| `negotiation_enabled` | مقروء | lib/features/rider_orders/data/negotiation_settings.dart<br>supabase/migrations/0072_negotiation.sql |
| `negotiation_min_percent` | مقروء | lib/features/rider_orders/data/negotiation_settings.dart<br>supabase/migrations/0072_negotiation.sql |
| `negotiation_max_percent` | مقروء | lib/features/rider_orders/data/negotiation_settings.dart<br>supabase/migrations/0072_negotiation.sql |

## مفاتيح التطبيق نفسه بيكتبها

اللوحة مش البيت الوحيد للقيمة: الملفات دي بتكتب الصف كله، فآخر واحد بيحفظ بيمسح تعديل التاني.

- `lib/core/theme/theme_settings.dart` — `theme`
- `lib/features/admin/data/admin_catalogue.dart` — `service_art`، `vehicle_options`، `vehicle_details`
