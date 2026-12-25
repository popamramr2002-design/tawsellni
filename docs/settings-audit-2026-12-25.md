# كل إعداد: مين بيقراه

اتعمل على `37dd82a` وعلى قاعدة الإنتاج زي ما هي دلوقتي. الطريقة: البحث عن **نص المفتاح** في كل جسم دالة/view/policy/trigger في `pg_proc`، وفي شجرة `lib/` كلها، وفي اللوحة. وبعدين: هل الدالة اللي بتقرا المفتاح بينداها حاجة؟ الجذور هي الـcron jobs والمشغّلات و`rpc` اللي التطبيق واللوحة بينادوا بيها، والانتشار من الدالة للدالة جوه `pg_proc`.

قواعد الحكم:

1. الكتالوج نفسه مش قارئ. لو المفتاح مالوش قارئ غير سطر الشرح، يبقى ميت.
2. البحث بنص المفتاح، مش باسم المتغير: `captain_location_validity_seconds` بيتقرا في Dart كـ`captainLocationValiditySeconds`، والبحث بالاسم لوحده بيفوّت كل قارئ في السيرفر.
3. مفتاح بيقراه دالة محدش بينداها = ميت زي أي ميت.
4. لو إعدادين معناهم واحد، الاتنين بيتقالوا.

**الخلاصة: 102 إعداد. 39 ميت. 14 السيرفر بس. 36 التطبيق بس. 13 الاتنين.**

## بيقراه الاتنين — 13

| المفتاح | الاسم | القارئ |
| --- | --- | --- |
| `captain_cash_in_hand_cap` | حد النقد في إيد المندوب | السيرفر: `captain_cash_in_hand_cap`, `captain_can_take_cash_order` · التطبيق: `lib/features/wallet/domain/entities/wallet_models.dart` |
| `captain_min_wallet_balance` | أقل رصيد في محفظة المندوب | السيرفر: `captain_accept_request` · التطبيق: `AppSettings.captainMinWalletBalance` (1 استخدام) |
| `commission_rides` | عمولة المشاوير | السيرفر: `company_commission_rate` · التطبيق: `AppSettings.commissionRides` (4 استخدام) |
| `market_zones` | مناطق ماركت طازة | السيرفر: `place_grocery_order`, `delivery_quote` · التطبيق: `lib/core/config/app_config.dart`, `lib/features/grocery/domain/entities/cart_model.dart` |
| `notifications` | قنوات الإشعارات | السيرفر: `courier_cancel_shipment`, `cleanup_old_data`, `captain_accept_request`, `review_document`, `review_gender_verification`, `submit_gender_verification`, `sync_role_activation`, `support_message_after_insert`, `order_message_after_insert`, `accept_offer`, `expire_stale_requests`, `check_shipment_payment_deadlines`, `notify_user`, `trg_requests_notify_cancel`, `notify_operator_order_accepted`, `nudge_unanswered_requests`, `notify_kitchen_orders_without_captain`, `notify_kitchen_orders_awaiting_acceptance`, `notify_kitchen_orders_never_dispatched`, `kitchen_order_notify`, `start_order_call` · التطبيق: `lib/core/deeplink/deep_link_handler.dart`, `lib/core/demo/demo_store.dart` |
| `vehicle_options` | خيارات المركبة | السيرفر: `request_fare` · التطبيق: `lib/features/admin/data/admin_catalogue.dart`, `lib/features/admin/data/admin_repository.dart` |
| `payments` | طرق الدفع | السيرفر: `complete_trip` · التطبيق: `lib/core/config/feature_flags.dart`, `lib/core/demo/demo_store.dart` |
| `base_fare` | الأجرة الأساسية (قديم) | السيرفر: `request_fare` · التطبيق: `AppSettings.baseFare` (59 استخدام) |
| `min_fare` | أقل أجرة (قديم) | السيرفر: `request_fare` · التطبيق: `AppSettings.minFare` (63 استخدام) |
| `negotiation_enabled` | تفاوض على السعر | السيرفر: `negotiation_enabled`, `offers_price_within_bounds`, `requests_price_from_catalogue`, `accept_offer` · التطبيق: `lib/features/rider_orders/data/negotiation_settings.dart` |
| `negotiation_max_percent` | أقصى نسبة تفاوض | السيرفر: `negotiation_bounds` · التطبيق: `lib/features/rider_orders/data/negotiation_settings.dart` |
| `negotiation_min_percent` | أقل نسبة تفاوض | السيرفر: `negotiation_bounds` · التطبيق: `lib/features/rider_orders/data/negotiation_settings.dart` |
| `service_fees` | رسوم الخدمة لكل خدمة | السيرفر: `place_kitchen_order`, `service_fee_for` · التطبيق: `lib/core/settings/service_fees.dart`, `lib/features/grocery/domain/entities/cart_model.dart` |

## بيقراه السيرفر بس — 14

| المفتاح | الاسم | القارئ |
| --- | --- | --- |
| `captain_alert_nudge_minutes` | فاصل تنبيه المندوب (دقيقة) | السيرفر: `request_nudge_minutes` · التطبيق: `AppSettings.captainAlertNudgeMinutes` (معرّف ومش مستخدم) |
| `captain_cash_settle_hour` | ساعة التسوية اليومية | السيرفر: `captain_cash_settle_hour`, `captain_can_take_cash_order` |
| `request_expiry_minutes` | بعد كام دقيقة يعتبر الطلب منتهي | السيرفر: `captain_accept_request`, `request_expiry_minutes`, `expire_stale_requests` |
| `request_expiry_sweep_minutes` | كل كام دقيقة يبصّ البرنامج | السيرفر: `captain_accept_request`, `request_expiry_sweep_minutes`, `expire_stale_requests` |
| `kitchen_deposit_max` | أقصى عربون للمطبخ | السيرفر: `kitchen_deposit_for` · التطبيق: `AppSettings.kitchenDepositMax` (معرّف ومش مستخدم) |
| `kitchen_deposit_min` | أقل عربون للمطبخ | السيرفر: `kitchen_deposit_for` · التطبيق: `AppSettings.kitchenDepositMin` (معرّف ومش مستخدم) |
| `kitchen_deposit_percent` | نسبة العربون | السيرفر: `kitchen_deposit_for` · التطبيق: `AppSettings.kitchenDepositPercent` (معرّف ومش مستخدم) |
| `kitchen_dispatch_hook_url` | رابط إرسال طلبات المطابخ | السيرفر: `kitchen_dispatch_alert_push`, `kitchen_order_notify` |
| `kitchen_dispatch_timeout_minutes` | مهلة إرسال طلب المطبخ (دقيقة) | السيرفر: `kitchen_dispatch_timeout_minutes`, `escalate_stale_kitchen_dispatches`, `dispatch_kitchen_order_internal`, `notify_kitchen_orders_without_captain`, `notify_kitchen_orders_awaiting_acceptance`, `notify_kitchen_orders_never_dispatched` |
| `kitchen_health_certificate_days` | صلاحية الشهادة الصحية (يوم) | السيرفر: `set_health_certificate_deadline`, `kitchen_health_certificate_days` |
| `kitchen_prep_default_minutes` | زمن التحضير الافتراضي (دقيقة) | السيرفر: `set_kitchen_order_status` |
| `request_expiry_last_sweep_at` | آخر مرة البرنامج بصّ | السيرفر: `expire_stale_requests` |
| `delivery_max_km` | أقصى مسافة توصيل | السيرفر: `delivery_max_km`, `delivery_quote` |
| `delivery_pricing` | تسعير التوصيل | السيرفر: `delivery_rates` |

## بيقراه التطبيق بس — 36

| المفتاح | الاسم | القارئ |
| --- | --- | --- |
| `captain_alert_repeat_seconds` | تكرار التنبيه (ثانية) | التطبيق: `AppSettings.captainAlertRepeatSeconds` (1 استخدام) |
| `captain_dashboard_enabled` | لوحة الكابتن | التطبيق: `lib/core/config/feature_flags.dart` |
| `captain_pin_enabled` | رمز الرحلة (PIN) | التطبيق: `lib/core/config/feature_flags.dart` |
| `captain_stats_enabled` | إحصائيات الكابتن | التطبيق: `lib/core/config/feature_flags.dart` |
| `captain_trip_enabled` | ملخص الأجرة للكابتن | التطبيق: `lib/core/config/feature_flags.dart` |
| `captain_vehicle_enabled` | شاشة مركبة الكابتن | التطبيق: `lib/core/config/feature_flags.dart` |
| `captain_withdraw_enabled` | سحب الكابتن | التطبيق: `lib/core/config/feature_flags.dart` |
| `ship_booking_enabled` | حجز الشحن | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/shipping/presentation/shipping_booking_screen.dart` |
| `ship_tracking_enabled` | تتبّع الشحنة | التطبيق: `lib/core/config/feature_flags.dart` |
| `grocery_enabled` | ماركت طازة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/grocery/data/supabase_grocery_repository.dart` |
| `grocery_tracking_enabled` | تتبّع طلب طازة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/grocery/presentation/checkout_screen.dart` |
| `booking_rules` | قواعد الحجز | التطبيق: `lib/features/home/presentation/home_screen.dart`, `lib/features/rider_orders/data/booking_rules.dart` |
| `font_customization_enabled` | تخصيص الخط | التطبيق: `lib/core/config/feature_flags.dart` |
| `general` | بيانات التطبيق العامة | التطبيق: `lib/features/kitchens/presentation/cook_menu_screen.dart` |
| `number_system` | شكل الأرقام | التطبيق: `lib/core/format/numbers.dart` |
| `realtime_enabled` | البث المباشر (Realtime) | التطبيق: `lib/core/config/feature_flags.dart`, `lib/core/realtime/poll_fallback.dart` |
| `safety_panel_enabled` | لوحة الأمان في حجز الرحلة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/safety/screens/ride_safety_entry_screen.dart` |
| `service_art` | صور الخدمات | التطبيق: `lib/core/router/shells.dart`, `lib/features/admin/data/admin_catalogue.dart` |
| `theme` | شكل التطبيق | التطبيق: `lib/core/debug/unknown_values_banner.dart`, `lib/core/observability/error_boundary.dart` |
| `tier_logic_enabled` | منطق الفئات (داخلي/خارجي/سفر) | التطبيق: `lib/core/config/feature_flags.dart` |
| `use_new_shells` | القوائم الأربعة الجديدة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/core/router/app_router.dart` |
| `vehicle_details` | تفاصيل فئات المركبات | التطبيق: `lib/features/admin/data/admin_catalogue.dart`, `lib/features/admin/presentation/screens/admin_settings_screen.dart` |
| `vehicle_min_years` | أقل عمر للمركبة | التطبيق: `lib/features/docs/presentation/onboarding_flow_screen.dart` |
| `card_payments_enabled` | الدفع بالبطاقة (فيزا / ماستركارد / ميزة) | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/rider_orders/data/order_submission.dart` |
| `payment_selector_enabled` | اختيار طريقة الدفع | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/grocery/presentation/checkout_screen.dart` |
| `price_per_km` | سعر الكيلومتر (قديم) | التطبيق: `AppSettings.pricePerKm` (2 استخدام) |
| `manual_otp_enabled` | كود الدخول اليدوي | التطبيق: `lib/features/auth/data/auth_repository.dart` |
| `ride_booking_enabled` | شاشة حجز الرحلة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/core/router/step2_routes.dart` |
| `ride_chat_enabled` | محادثة الرحلة | التطبيق: `lib/core/config/feature_flags.dart` |
| `ride_rating_enabled` | تقييم الرحلة | التطبيق: `lib/core/config/feature_flags.dart` |
| `ride_tracking_enabled` | تتبّع الرحلة | التطبيق: `lib/core/config/feature_flags.dart` |
| `school_captain_enabled` | شاشة كابتن المدرسة | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/school/presentation/captain_school_trip_screen.dart` |
| `school_parent_enabled` | شاشات ولي الأمر | التطبيق: `lib/core/config/feature_flags.dart`, `lib/features/school/presentation/absence_report_screen.dart` |
| `school_tracking_enabled` | تتبّع رحلة المدرسة | التطبيق: `lib/core/config/feature_flags.dart` |
| `min_withdrawal` | حد السحب الأدنى | التطبيق: `AppSettings.minWithdrawal` (15 استخدام) |
| `ride_zones` | مناطق المشاوير | التطبيق: `lib/core/logic/tier_detector.dart`, `lib/core/widgets/tier_badge.dart` |

## ميت — 39

| المفتاح | الاسم | القارئ |
| --- | --- | --- |
| `cancel_fee` | رسوم الإلغاء | التطبيق: `AppSettings.cancelFee` (معرّف ومش مستخدم) |
| `free_cancel_minutes` | مدة الإلغاء المجاني (دقيقة) | التطبيق: `AppSettings.freeCancelMinutes` (معرّف ومش مستخدم) |
| `captain_cash_block_balance` | رصيد إيقاف الكاش | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `captain_cash_warning_balance` | رصيد تحذير الكاش | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `captain_ready_minutes_before` | دقائق قبل ميعاد المشوار | التطبيق: `AppSettings.captainReadyMinutesBefore` (معرّف ومش مستخدم) |
| `min_rating_to_receive` | أقل تقييم لاستلام طلبات | التطبيق: `AppSettings.minRatingToReceive` (معرّف ومش مستخدم) |
| `commission_craftsman` | عمولة الصنايعي | التطبيق: `AppSettings.commissionCraftsman` (معرّف ومش مستخدم) |
| `commission_delivery` | عمولة التوصيل | التطبيق: `AppSettings.commissionDelivery` (معرّف ومش مستخدم) |
| `commission_food` | عمولة الأكل البيتي | التطبيق: `AppSettings.commissionFood` (معرّف ومش مستخدم) |
| `commission_tutoring` | عمولة الدروس | التطبيق: `AppSettings.commissionTutoring` (معرّف ومش مستخدم) |
| `captain_location_validity_seconds` | مدة صلاحية موقع المندوب (ثانية) | التطبيق: `AppSettings.captainLocationValiditySeconds` (معرّف ومش مستخدم) |
| `max_dispatch_distance_km` | أقصى مسافة توزيع | التطبيق: `AppSettings.maxDispatchDistanceKm` (معرّف ومش مستخدم) |
| `offer_countdown_seconds` | مدة العد التنازلي للعرض (ثانية) | التطبيق: `AppSettings.offerCountdownSeconds` (معرّف ومش مستخدم) |
| `redistribution_count` | عدد مرات إعادة التوزيع | التطبيق: `AppSettings.redistributionCount` (معرّف ومش مستخدم) |
| `shipment_auto_assign_deadline_minutes` | مهلة الإسناد التلقائي (دقيقة) | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `shipment_payment_grace_minutes` | مهلة دفع الشحنة (دقيقة) | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `shipment_platform_fee_percent` | نسبة المنصة على الشحن | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `food_delivery_minutes` | مدة توصيل الأكل (دقيقة) | التطبيق: `AppSettings.foodDeliveryMinutes` (معرّف ومش مستخدم) |
| `kitchen_payment_percentages` | نسب تحصيل المطابخ | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `launch_phase` | مرحلة الإطلاق | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `system_state` | حالة النظام | مفيش قارئ — لا في `pg_proc` ولا في شجرة Dart |
| `insurance_min_trips` | عدد الرحلات قبل التأمين | التطبيق: `AppSettings.insuranceMinTrips` (معرّف ومش مستخدم) |
| `insurance_paid_by` | مين بيدفع التأمين | التطبيق: `AppSettings.insurancePaidBy` (معرّف ومش مستخدم) |
| `insurance_required` | التأمين مطلوب | التطبيق: `AppSettings.insuranceRequired` (معرّف ومش مستخدم) |
| `payment_mode_craftsman` | طريقة دفع الصنايعي | التطبيق: `AppSettings.paymentModeCraftsman` (معرّف ومش مستخدم) |
| `payment_mode_delivery` | طريقة دفع التوصيل | التطبيق: `AppSettings.paymentModeDelivery` (معرّف ومش مستخدم) |
| `payment_mode_food` | طريقة دفع الأكل البيتي | التطبيق: `AppSettings.paymentModeFood` (معرّف ومش مستخدم) |
| `payment_mode_rides` | طريقة دفع المشاوير | التطبيق: `AppSettings.paymentModeRides` (معرّف ومش مستخدم) |
| `payment_mode_tutoring` | طريقة دفع الدروس | التطبيق: `AppSettings.paymentModeTutoring` (معرّف ومش مستخدم) |
| `peak_end_hour` | نهاية الذروة (قديم) | التطبيق: `AppSettings.peakEndHour` (معرّف ومش مستخدم) |
| `peak_multiplier` | مضاعف وقت الذروة (قديم) | التطبيق: `AppSettings.peakMultiplier` (معرّف ومش مستخدم) |
| `peak_start_hour` | بداية الذروة (قديم) | التطبيق: `AppSettings.peakStartHour` (معرّف ومش مستخدم) |
| `price_per_min` | سعر الدقيقة (قديم) | التطبيق: `AppSettings.pricePerMin` (معرّف ومش مستخدم) |
| `vehicle_class_multiplier` | معامل فئة العربية (قديم) | التطبيق: `AppSettings.vehicleClassMultiplier` (معرّف ومش مستخدم) |
| `refund_policy_no_show` | سياسة العميل الغايب | التطبيق: `AppSettings.refundPolicyNoShow` (معرّف ومش مستخدم) |
| `wait_at_door_minutes` | انتظار الكابتن عند الباب (دقيقة) | التطبيق: `AppSettings.waitAtDoorMinutes` (معرّف ومش مستخدم) |
| `default_lessons` | عدد الحصص الافتراضي | التطبيق: `AppSettings.defaultLessons` (معرّف ومش مستخدم) |
| `max_withdrawal_daily` | حد السحب اليومي | التطبيق: `AppSettings.maxWithdrawalDaily` (معرّف ومش مستخدم) |
| `payout_delay_days` | مدة صرف المستحقات (يوم) | التطبيق: `AppSettings.payoutDelayDays` (معرّف ومش مستخدم) |

## دالة بتقرا المفتاح ومحدش بينداها — ميت رغم إن فيه قارئ

| المفتاح | الدالة | مين بينادي الدالة |
| --- | --- | --- |
| `captain_cash_block_balance` | `captain_cash_block_balance` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `captain_cash_in_hand_cap` | `captain_cash_warning_level`, `captain_collect_kitchen_cash`, `captain_cash_preview` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `captain_cash_warning_balance` | `captain_cash_warning_balance`, `captain_collect_kitchen_cash` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `captain_min_wallet_balance` | `captain_accept_shipment` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `shipment_payment_grace_minutes` | `captain_accept_shipment` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `shipment_platform_fee_percent` | `captain_collect_cod` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `kitchen_payment_percentages` | `kitchen_payment_percentages` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `notifications` | `sender_confirm_return`, `revise_kitchen_order_ready_time`, `admin_cancel_request`, `admin_remove_dish` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `base_fare` | `resolved_class_fare` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `min_fare` | `resolved_class_fare` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `max_withdrawal_daily` | `request_withdrawal` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |
| `min_withdrawal` | `request_withdrawal` | محدش: لا cron ولا مشغّل ولا `rpc` من التطبيق ولا من اللوحة |

## إعدادين لمعنى واحد

| الإعداد | المعنى | مين بيقرا |
| --- | --- | --- |
| `deposit_pct` = 20 و `kitchen_deposit_percent` = 20 | نسبة العربون | `deposit_pct` ميت؛ `kitchen_deposit_percent` بيقراه `kitchen_deposit_for()` و`place_kitchen_order` |
| `commission_food` = 15 و `kitchens.commission_pct` (0 و 5 في مطبخين) | عمولة المطبخ | `commission_food` ميت؛ العمود بيقراه `place_kitchen_order` |
| `general.min_order` = 0 و `market_zones[].min_order` = 50 | أقل قيمة طلب | الزون بيقراه `delivery_quote`؛ العام بيتقراه التطبيق كاحتياطي |
| `delivery_pricing` (10 + 5/كم) و `delivery_max_km` | تسعير التوصيل | `delivery_rates()` و`delivery_max_km()` — الاتنين حيّين، ومش متعارضين: واحد سعر وواحد مدى |

## الدفعة الجاية — مش الليلة

1. **`maintenance_message` يبقى صف لوحده.** دلوقتي هو حقل جوه `general` ومحدش بيقراه، فلو
   التطبيق قفل للصيانة، العميل مش هيشوف سبب. أول ما حالة الصيانة تتوصل، الرسالة تتقرا في
   نفس التغيير — صيانة من غير رسالة أسوأ من مفيش صيانة.
2. **`min_order` بعده**، لأنه فلوس: قيمة المنطقة هي الشغّالة، والعام يتساوى بيها أو يتشال.
3. **`currency`** — التطبيق بيكتب الفلوس من ثابت (`AppConfig.currencySymbolAr`)، فاختيار
   العملة في اللوحة مش بيغيّر حاجة. يا يتوصل يا يتشال: اختيار عملة مش بيغيّر العملة أسوأ
   التلاتة لأنه بيبان أكثرهم رسمية.

`theme` مفيهوش حقول ميتة: `theme_id` بيتقرا في `theme_settings.dart`، والألوان بتتقرا من
theme tokens.

## اللي مش في الجدول

الإعدادين الجداد `delivery_photo_required` و`delivery_code_required` في `20261225_delivery_proof_switches.sql` مش مطبّقين، فمش ضمن الـ102. لما ينزلوا، قارئهم `advance_trip` عن طريق `delivery_photo_required()` و`delivery_code_required()`.
