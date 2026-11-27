-- Vehicle details the rider reads before booking, and the booking rules the
-- app enforces. Both rows are editable from the dashboard:
--   * المركبات: الصور والتفاصيل والأسعار  → key = 'vehicle_details'
--   * إعدادات التطبيق                     → key = 'booking_rules'
--
-- Keys match `shared/service_art_catalog.json` (`freight:تروسيكل`,
-- `inside_city:ملاكي` …), exactly like `service_art` and `vehicle_options`, so
-- one vehicle card is edited in one place.

insert into public.app_settings (key, value)
values (
  'vehicle_details',
  '{
    "inside_city:موتوسيكل": {
      "description": "موتوسيكل سريع للمستندات والطرود الصغيرة، يتجاوز الزحام ويسلّم في أسرع وقت.",
      "min_weight_kg": 1,
      "max_weight_kg": 25,
      "seats": 1,
      "note": "لا يصلح للأجهزة الكبيرة أو الأثاث."
    },
    "inside_city:ملاكي": {
      "description": "سيارة ملاكي مكيفة، شنطة متوسطة، مناسبة للركاب وللطرود التي تحتاج عناية.",
      "min_weight_kg": 1,
      "max_weight_kg": 80,
      "seats": 4,
      "note": "الشنطة تتسع لشنطتين متوسطتين."
    },
    "inside_city:مميز": {
      "description": "سيارة أحدث موديل بمستوى راحة أعلى، مناسبة للمواعيد والمطارات.",
      "min_weight_kg": 1,
      "max_weight_kg": 90,
      "seats": 4,
      "note": "تأتي مع مياه وحامل هاتف."
    },
    "inside_city:فان": {
      "description": "فان بصندوق مغلق واسع، يحفظ الشحنة من الشمس والتراب ويناسب الطلبات الكبيرة.",
      "min_weight_kg": 20,
      "max_weight_kg": 1200,
      "seats": 2,
      "note": "الباب الخلفي يتسع لطبليات صغيرة."
    },
    "inside_city:طرود": {
      "description": "توصيل طرود ومستندات داخل المدينة، مع تتبع الكابتن حتى التسليم.",
      "min_weight_kg": 1,
      "max_weight_kg": 30,
      "seats": 1,
      "note": "اكتب وصف الطرد وحجمه حتى يختار الكابتن المركبة المناسبة."
    },
    "freight:تروسيكل": {
      "description": "تروسيكل بصندوق مفتوح بحواف عالية، الأفضل للمشاوير الضيقة والمناطق الشعبية.",
      "min_weight_kg": 20,
      "max_weight_kg": 400,
      "seats": 1,
      "note": "يفضل تغليف الأجهزة القابلة للكسر وربط الشحنة."
    },
    "freight:ربع نقل": {
      "description": "سيارة ربع نقل بصندوق مفتوح، مناسبة للأثاث الصغير وأدوات البناء والطلبات المتوسطة.",
      "min_weight_kg": 50,
      "max_weight_kg": 1000,
      "seats": 2,
      "note": "يفتح الجانب للتحميل من الرصيف."
    },
    "freight:نص نقل": {
      "description": "نصف نقل بصندوق أطول وحمولة أكبر، يناسب نقل الأثاث والتجهيزات.",
      "min_weight_kg": 100,
      "max_weight_kg": 2000,
      "seats": 3,
      "note": "يمكن إرسال شخصين للمساعدة في التحميل."
    },
    "freight:نقل": {
      "description": "شاحنة نقل كبيرة بصندوق مغلق، لكل شحنة ثقيلة أو كمية كبيرة في مشوار واحد.",
      "min_weight_kg": 300,
      "max_weight_kg": 5000,
      "seats": 3,
      "note": "التسليم يحتاج ترتيب عمال تحميل عند الوصول."
    },
    "freight:فان": {
      "description": "فان مغلق مناسب للطرود والشحنات الحساسة والتوصيل بين المحافظات.",
      "min_weight_kg": 20,
      "max_weight_kg": 1200,
      "seats": 2,
      "note": "يُغلق الصندوق بالكامل للحفاظ على الشحنة."
    }
  }'::jsonb
)
on conflict (key) do nothing;

insert into public.app_settings (key, value)
values (
  'booking_rules',
  '{
    "shipment_notes_min_chars": 10,
    "max_extra_stops": 5,
    "default_payment_method": "cash"
  }'::jsonb
)
on conflict (key) do nothing;
