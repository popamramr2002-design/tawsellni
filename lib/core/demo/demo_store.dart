import 'dart:async';

import '../config/app_config.dart';
import '../../features/auth/domain/entities/app_user.dart';
import '../../features/captain/domain/commission.dart';
import '../../features/captain/domain/entities/captain_models.dart';
import '../../features/docs/domain/entities/captain_document.dart';
import '../../features/market/domain/entities/market_models.dart';
import '../../features/news/domain/entities/news_models.dart';
import '../../features/rider_orders/domain/entities/offer_and_trip.dart';
import '../../features/rider_orders/domain/entities/ride_request.dart';
import '../../features/rider_orders/domain/entities/service_type.dart';
import '../../features/school/domain/entities/school_models.dart';
import '../../features/school/domain/entities/student_models.dart';
import '../../features/support/domain/entities/support_models.dart';
import '../../features/wallet/domain/entities/manual_payment.dart';
import '../../features/wallet/domain/entities/wallet_models.dart';

/// In-memory stand-in for the Supabase backend, used only when no project credentials
/// are configured (`AppConfig.demoMode`). It deliberately mirrors the same tables,
/// constraints and transitions so screens behave identically in preview mode:
/// requests expire, offers arrive, the captain moves, commission is deducted, levels
/// are recomputed.
class DemoStore {
  DemoStore._() {
    _seedWallets();
    _seedNews();
    _seedSchoolTransport();
    _seedSchoolChildren();
  }

  static final DemoStore instance = DemoStore._();

  static const String riderId = 'demo-rider';
  static const String captainId = 'demo-captain';

  final List<ServiceType> services = ServiceType.fallback;
  final List<CaptainLevel> levels = CaptainLevel.fallback;

  final List<MarketCategory> categories = <MarketCategory>[
    const MarketCategory(id: 'c-veg', name: 'خضروات', slug: 'vegetables', icon: 'eco', sortOrder: 1),
    const MarketCategory(id: 'c-fruit', name: 'فواكه', slug: 'fruits', icon: 'nutrition', sortOrder: 2),
    const MarketCategory(id: 'c-meat', name: 'لحوم', slug: 'meat', icon: 'set_meal', sortOrder: 3),
    const MarketCategory(id: 'c-poultry', name: 'دواجن', slug: 'poultry', icon: 'egg', sortOrder: 4),
    const MarketCategory(id: 'c-grocery', name: 'بقالة', slug: 'groceries', icon: 'shopping_basket', sortOrder: 5),
  ];

  final List<MarketProduct> products = <MarketProduct>[
    const MarketProduct(id: 'p1', categoryId: 'c-veg', name: 'طماطم بلدي', price: 12.5, unit: 'كيلو', stock: 120),
    const MarketProduct(id: 'p2', categoryId: 'c-veg', name: 'خيار طازج', price: 14, unit: 'كيلو', discount: 10, stock: 90),
    const MarketProduct(id: 'p3', categoryId: 'c-veg', name: 'بطاطس', price: 11, unit: 'كيلو', stock: 200),
    const MarketProduct(id: 'p4', categoryId: 'c-veg', name: 'بصل أحمر', price: 9.75, unit: 'كيلو', stock: 150),
    const MarketProduct(id: 'p5', categoryId: 'c-fruit', name: 'موز بلدي', price: 24, unit: 'كيلو', discount: 5, stock: 80),
    const MarketProduct(id: 'p6', categoryId: 'c-fruit', name: 'تفاح أحمر', price: 38, unit: 'كيلو', stock: 60),
    const MarketProduct(id: 'p7', categoryId: 'c-fruit', name: 'برتقال عصير', price: 16.5, unit: 'كيلو', stock: 110),
    const MarketProduct(id: 'p8', categoryId: 'c-meat', name: 'لحمة بتلو مفرومة', price: 210, unit: 'كيلو', stock: 25),
    const MarketProduct(id: 'p9', categoryId: 'c-meat', name: 'لحمة كندوز', price: 240, unit: 'كيلو', stock: 0),
    const MarketProduct(id: 'p10', categoryId: 'c-poultry', name: 'دجاج بلدي', price: 95, unit: 'كيلو', stock: 40),
    const MarketProduct(id: 'p11', categoryId: 'c-poultry', name: 'صدور دجاج', price: 130, unit: 'كيلو', discount: 8, stock: 35),
    const MarketProduct(id: 'p12', categoryId: 'c-grocery', name: 'أرز مصري', price: 28, unit: 'كيلو', stock: 90),
    const MarketProduct(id: 'p13', categoryId: 'c-grocery', name: 'زيت عباد الشمس', price: 65, unit: 'لتر', stock: 70),
    const MarketProduct(id: 'p14', categoryId: 'c-grocery', name: 'سكر', price: 34, unit: 'كيلو', stock: 80),
    const MarketProduct(id: 'p15', categoryId: 'c-grocery', name: 'شاي', price: 52, unit: 'كيس', stock: 45),
  ];

  final List<RideRequest> requests = <RideRequest>[];
  final List<DriverOffer> offers = <DriverOffer>[];
  final List<Trip> trips = <Trip>[];
  final List<MarketOrder> marketOrders = <MarketOrder>[];
  final List<Complaint> complaints = <Complaint>[];
  final List<AppNotification> notifications = <AppNotification>[];
  final List<WalletTransaction> transactions = <WalletTransaction>[];

  final List<NewsPost> newsPosts = <NewsPost>[];
  final Map<String, List<NewsComment>> newsComments = <String, List<NewsComment>>{};
  final Map<String, Set<String>> newsLikes = <String, Set<String>>{};

  /// Manual wallet payments (Vodafone/Etisalat Cash transfers reviewed by an admin).
  /// Demo-only transfer targets so the top-up flow stays reviewable offline.
  /// The production defaults are empty on purpose (see [PaymentSettings]).
  PaymentSettings paymentSettings = const PaymentSettings(
    vodafoneNumber: '01000000000',
    etisalatNumber: '01100000000',
    instaPayAddress: 'demo@instapay',
  );
  final List<TopUpRequest> topUps = <TopUpRequest>[];
  final List<WithdrawalRequest> withdrawals = <WithdrawalRequest>[];
  final Map<String, PayoutDetails> payoutDetails = <String, PayoutDetails>{
    captainId: const PayoutDetails(provider: CashProvider.vodafoneCash, number: '01098765432'),
  };

  /// School transport: the schools the platform serves and the monthly seats.
  final List<School> schools = <School>[
    const School(
      id: 'school-nile',
      name: 'مدرسة النيل الدولية',
      area: 'المعادي',
      address: 'شارع 9، المعادي، القاهرة',
      lat: 29.9603,
      lng: 31.2569,
      stages: <String>['ابتدائي', 'إعدادي'],
    ),
    const School(
      id: 'school-mostakbal',
      name: 'مدرسة المستقبل للغات',
      area: 'مدينة نصر',
      address: 'عباس العقاد، مدينة نصر، القاهرة',
      lat: 30.0511,
      lng: 31.3437,
      stages: <String>['حضانة', 'ابتدائي'],
    ),
    const School(
      id: 'school-elite',
      name: 'أكاديمية النخبة',
      area: 'المهندسين',
      address: 'شارع جامعة الدول، المهندسين، الجيزة',
      lat: 30.0561,
      lng: 31.2001,
      stages: <String>['ابتدائي', 'إعدادي', 'ثانوي'],
    ),
    const School(
      id: 'school-andalus',
      name: 'مدارس الأندلس',
      area: 'مصر الجديدة',
      address: 'شارع الميرغني، مصر الجديدة، القاهرة',
      lat: 30.0918,
      lng: 31.3236,
      stages: <String>['ابتدائي'],
    ),
    const School(
      id: 'school-noor',
      name: 'مدرسة النور الابتدائية',
      area: 'فيصل',
      address: 'شارع الملك فيصل، الجيزة',
      lat: 30.0079,
      lng: 31.1763,
      stages: <String>['ابتدائي'],
    ),
    const School(
      id: 'school-city',
      name: 'مدارس سيتي الدولية',
      area: 'التجمع الخامس',
      address: 'الحي الأول، التجمع الخامس، القاهرة الجديدة',
      lat: 30.0074,
      lng: 31.4803,
      stages: <String>['حضانة', 'ابتدائي', 'إعدادي'],
    ),
  ];
  final List<SchoolSubscription> schoolSubscriptions = <SchoolSubscription>[];

  /// Children registered by guardians, their bills, absence notices and the
  /// daily attendance the captain marks. Mirrors `students`,
  /// `school_invoices`, `absence_reports` and `school_attendance`.
  final List<Student> students = <Student>[];
  final List<SchoolInvoice> schoolInvoices = <SchoolInvoice>[];
  final List<AbsenceReport> absenceReports = <AbsenceReport>[];
  final List<ParentMessage> parentMessages = <ParentMessage>[];
  final Map<String, SchoolAttendanceStatus> schoolAttendance =
      <String, SchoolAttendanceStatus>{};

  final List<CaptainDocument> documents = <CaptainDocument>[
    const CaptainDocument(
      id: 'd1',
      kind: DocumentKind.selfie,
      status: DocumentStatus.approved,
      fileUrl: 'demo/selfie',
    ),
    const CaptainDocument(
      id: 'd2',
      kind: DocumentKind.nationalId,
      side: DocumentSide.front,
      status: DocumentStatus.approved,
      fileUrl: 'demo/id-front',
      number: '29801234567890',
    ),
    const CaptainDocument(
      id: 'd3',
      kind: DocumentKind.nationalId,
      side: DocumentSide.back,
      status: DocumentStatus.approved,
      fileUrl: 'demo/id-back',
    ),
    CaptainDocument(
      id: 'd4',
      kind: DocumentKind.drivingLicense,
      side: DocumentSide.front,
      status: DocumentStatus.approved,
      fileUrl: 'demo/license-front',
      expiresAt: DateTime.now().add(const Duration(days: 400)),
    ),
    CaptainDocument(
      id: 'd5',
      kind: DocumentKind.drivingLicense,
      side: DocumentSide.back,
      status: DocumentStatus.approved,
      fileUrl: 'demo/license-back',
      expiresAt: DateTime.now().add(const Duration(days: 400)),
    ),
    const CaptainDocument(
      id: 'd6',
      kind: DocumentKind.vehicleLicense,
      side: DocumentSide.front,
      status: DocumentStatus.approved,
      fileUrl: 'demo/vehicle-license-front',
    ),
    const CaptainDocument(
      id: 'd7',
      kind: DocumentKind.vehiclePhoto,
      status: DocumentStatus.approved,
      fileUrl: 'demo/vehicle-photo',
    ),
  ];

  CaptainProfile captain = const CaptainProfile(
    userId: captainId,
    name: 'كريم عبد التواب',
    phone: '201098765432',
    rating: 4.9,
    tripsCount: 143,
    experienceYears: 4,
    active: false,
    lat: 30.0444,
    lng: 31.2357,
    docsVerified: true,
    level: CaptainLevel(
      id: 'gold',
      name: 'ذهبي',
      minTrips: 120,
      maxComplaints: 5,
      commissionDiscount: 8,
      sort: 4,
    ),
    vehicle: VehicleInfo(
      id: 'v1',
      type: 'private',
      brand: 'هيونداي',
      model: 'فيرنا',
      plate: 'ف ي ر 233',
      color: 'فضي',
      year: 2019,
      verified: true,
    ),
  );

  double walletBalance = 312.75;
  double riderWalletBalance = 486.50;

  /// Signed-in user of the demo session (null until an OTP is verified).
  AppUser? sessionUser;

  final StreamController<List<RideRequest>> _requestCtrl =
      StreamController<List<RideRequest>>.broadcast();
  final StreamController<List<DriverOffer>> _offerCtrl =
      StreamController<List<DriverOffer>>.broadcast();
  final StreamController<Trip?> _tripCtrl = StreamController<Trip?>.broadcast();
  final StreamController<({double lat, double lng})> _locationCtrl =
      StreamController<({double lat, double lng})>.broadcast();
  final StreamController<CaptainProfile> _captainCtrl = StreamController<CaptainProfile>.broadcast();

  Stream<List<RideRequest>> get requestStream => _requestCtrl.stream;
  Stream<List<DriverOffer>> get offerStream => _offerCtrl.stream;
  Stream<Trip?> get tripStream => _tripCtrl.stream;
  Stream<({double lat, double lng})> get captainLocationStream => _locationCtrl.stream;
  Stream<CaptainProfile> get captainStream => _captainCtrl.stream;

  bool _seeded = false;
  Timer? _moveTimer;

  /// Seeds a couple of nearby captain-side requests once, on first captain-home load.
  void seedCaptainFeed() {
    if (_seeded) return;
    _seeded = true;
    final DateTime now = DateTime.now();
    requests.addAll(<RideRequest>[
      RideRequest(
        id: 'r-nearby-1',
        riderId: 'other-1',
        serviceTypeId: 'parcel',
        variant: null,
        pickup: const GeoPoint(lat: 30.0501, lng: 31.2412, address: 'شارع الجيش، العتبة'),
        dropoff: const GeoPoint(lat: 30.0626, lng: 31.2497, address: 'شارع عبد العزيز، وسط البلد'),
        distanceKm: 2.4,
        durationMin: 9,
        suggestedPrice: 38,
        riderPrice: 40,
        notes: 'طرود قابلة للكسر - من فضلك احترس',
        status: RequestStatus.searching,
        createdAt: now.subtract(const Duration(minutes: 2)),
        serviceName: 'طرود',
        riderName: 'سارة ع.',
        riderRating: 4.8,
      ),
      RideRequest(
        id: 'r-nearby-2',
        riderId: 'other-2',
        serviceTypeId: 'inside_city',
        variant: 'ربع نقل',
        pickup: const GeoPoint(lat: 30.0332, lng: 31.2336, address: 'التحرير، وسط البلد'),
        dropoff: const GeoPoint(lat: 30.0211, lng: 31.2025, address: 'الدقي، الجيزة'),
        distanceKm: 6.8,
        durationMin: 22,
        suggestedPrice: 78,
        riderPrice: 85,
        tripMode: TripMode.oneWay,
        status: RequestStatus.searching,
        createdAt: now.subtract(const Duration(minutes: 5)),
        serviceName: 'ربع نقل',
        riderName: 'كريم ح.',
        riderRating: 5,
      ),
    ]);
    _emitRequests();
  }

  // ---------- rider side ----------
  RideRequest createRequest(RideRequest request) {
    requests.insert(0, request);
    _emitRequests();
    // pretend two captains answer within a few seconds
    Timer(const Duration(seconds: 4), () => addDemoOffer(request.id, 1));
    Timer(const Duration(seconds: 9), () => addDemoOffer(request.id, 2));
    return request;
  }

  /// Adds a simulated captain bid (also used by tests and the demo timers).
  void addDemoOffer(String requestId, int index) {
    final RideRequest? request = requests.where((RideRequest r) => r.id == requestId).firstOrNull;
    if (request == null || !request.status.isOpen) return;
    final double price = index == 1 ? request.offeredPrice : request.offeredPrice * 1.08;
    offers.insert(
      0,
      DriverOffer(
        id: 'o-$requestId-$index',
        requestId: requestId,
        captainId: index == 1 ? captainId : 'demo-captain-2',
        price: double.parse(price.toStringAsFixed(2)),
        etaMinutes: index == 1 ? 6 : 11,
        createdAt: DateTime.now(),
        captainName: index == 1 ? 'محمد سيد' : 'حسن عبد الله',
        captainRating: index == 1 ? 4.9 : 4.7,
        captainTrips: index == 1 ? 143 : 87,
        distanceKm: index == 1 ? 1.2 : 2.6,
        vehicleLabel: index == 1 ? 'تويوتا كورولا • س ط ص 4821' : 'كيا سيراتو • ر ن م 9931',
      ),
    );
    _emitRequests();
    _emitOffers();
  }

  void cancelRequest(String requestId, String reason) {
    final int index = requests.indexWhere((RideRequest r) => r.id == requestId);
    if (index >= 0) {
      requests[index] = requests[index].copyWith(status: RequestStatus.cancelled);
    }
    for (int i = 0; i < offers.length; i++) {
      if (offers[i].requestId == requestId && offers[i].status == OfferStatus.pending) {
        offers[i] = DriverOffer(
          id: offers[i].id,
          requestId: offers[i].requestId,
          captainId: offers[i].captainId,
          price: offers[i].price,
          status: OfferStatus.rejected,
          captainName: offers[i].captainName,
        );
      }
    }
    _emitRequests();
    _emitOffers();
  }

  Trip acceptOffer(String offerId) {
    final DriverOffer offer = offers.firstWhere((DriverOffer o) => o.id == offerId);
    for (int i = 0; i < offers.length; i++) {
      if (offers[i].requestId == offer.requestId) {
        offers[i] = DriverOffer(
          id: offers[i].id,
          requestId: offers[i].requestId,
          captainId: offers[i].captainId,
          price: offers[i].price,
          status: offers[i].id == offerId ? OfferStatus.accepted : OfferStatus.rejected,
          captainName: offers[i].captainName,
        );
      }
    }
    final RideRequest request = requests.firstWhere((RideRequest r) => r.id == offer.requestId);
    request.copyWith(status: RequestStatus.accepted);
    final int index = requests.indexWhere((RideRequest r) => r.id == offer.requestId);
    requests[index] = requests[index].copyWith(status: RequestStatus.accepted);

    final Trip trip = Trip(
      id: 't-${offer.requestId}',
      requestId: offer.requestId,
      captainId: offer.captainId,
      status: TripStatus.arriving,
      finalPrice: offer.price,
      // Same rule as `commission_rate_for()` in the SQL functions: the company
      // rate minus the captain's current level discount.
      commissionRate: const CommissionCalculator().rateFor(captain.level),
      distanceKm: request.distanceKm,
      durationMin: request.durationMin,
      acceptedAt: DateTime.now(),
      captain: CaptainInfo(
        id: offer.captainId,
        name: offer.captainName,
        phone: '201000000001',
        rating: offer.captainRating,
        trips: offer.captainTrips,
        vehicleLabel: offer.vehicleLabel,
        plate: 'س ط ص 4821',
      ),
      pickupAddress: request.pickup.address,
      dropAddress: request.dropoff?.address,
      serviceName: request.serviceName,
      notes: request.notes,
    );
    trips.insert(0, trip);
    _emitRequests();
    _emitOffers();
    _emitTrip(trip);
    _startMovement(request, trip);
    return trip;
  }

  void _startMovement(RideRequest request, Trip trip) {
    _moveTimer?.cancel();
    double lat = request.pickup.lat + 0.012;
    double lng = request.pickup.lng + 0.010;
    _locationCtrl.add((lat: lat, lng: lng));
    int ticks = 0;
    _moveTimer = Timer.periodic(const Duration(seconds: 3), (Timer timer) {
      ticks++;
      lat += (request.pickup.lat - lat) * 0.25;
      lng += (request.pickup.lng - lng) * 0.25;
      _locationCtrl.add((lat: lat, lng: lng));
      if (ticks == 3) updateTripStatus(trip.id, TripStatus.arrived);
      if (ticks == 5) updateTripStatus(trip.id, TripStatus.started);
      if (ticks >= 16 || trip.status == TripStatus.delivered) {
        timer.cancel();
      }
    });
  }

  void updateTripStatus(String tripId, TripStatus status) {
    final int index = trips.indexWhere((Trip t) => t.id == tripId);
    if (index < 0) return;
    Trip trip = trips[index].copyWith(status: status);
    if (status == TripStatus.delivered || status == TripStatus.completed) {
      trip = trip.copyWith(status: TripStatus.completed, completedAt: DateTime.now());
    }
    trips[index] = trip;
    if (status == TripStatus.delivered || status == TripStatus.completed) {
      _settleTrip(trip);
    }
    final int reqIndex = requests.indexWhere((RideRequest r) => r.id == trip.requestId);
    if (reqIndex >= 0) {
      final RequestStatus reqStatus = switch (status) {
        TripStatus.started => RequestStatus.inProgress,
        TripStatus.delivered || TripStatus.completed => RequestStatus.completed,
        _ => requests[reqIndex].status,
      };
      requests[reqIndex] = requests[reqIndex].copyWith(status: reqStatus);
      _emitRequests();
    }
    _emitTrip(trip);
  }

  void _settleTrip(Trip trip) {
    final double commission = (trip.finalPrice * trip.commissionRate / 100 * 100).roundToDouble() / 100;
    final int index = trips.indexWhere((Trip t) => t.id == trip.id);
    if (index >= 0) {
      trips[index] = Trip(
        id: trip.id,
        requestId: trip.requestId,
        captainId: trip.captainId,
        status: TripStatus.completed,
        finalPrice: trip.finalPrice,
        commissionRate: trip.commissionRate,
        commissionAmount: commission,
        distanceKm: trip.distanceKm,
        durationMin: trip.durationMin,
        acceptedAt: trip.acceptedAt,
        completedAt: DateTime.now(),
        captain: trip.captain,
        pickupAddress: trip.pickupAddress,
        dropAddress: trip.dropAddress,
        serviceName: trip.serviceName,
      );
    }
    transactions.insert(
      0,
      WalletTransaction(
        id: 'tx-${trip.id}',
        type: WalletTransactionType.commission,
        amount: -commission,
        userId: captainId,
        distanceKm: trip.distanceKm,
        createdAt: DateTime.now(),
        note: 'عمولة المنصة على الرحلة',
      ),
    );
    walletBalance -= commission;
    notifications.insert(
      0,
      AppNotification(
        id: 'n-${trip.id}',
        title: 'تم التسليم',
        body: 'تم تسليم الطلب بنجاح. لا تنسَ تقييم الكابتن.',
        createdAt: DateTime.now(),
        payload: <String, dynamic>{'trip_id': trip.id},
      ),
    );
  }

  void rateTrip(String tripId, int stars, String? comment) {
    final int index = trips.indexWhere((Trip t) => t.id == tripId);
    if (index >= 0) {
      // The caller is whoever is signed in: the customer's half moves
      // `riderRated`, the captain's moves his own star (the record prints his).
      final Trip trip = trips[index];
      trips[index] = trip.copyWith(
        riderRated: true,
        captainRated: true,
        myRatingStars: stars,
      );
    }
  }

  // ---------- wallet: manual cash payments ----------

  void _seedWallets() {
    final DateTime now = DateTime.now();
    const List<({int daysAgo, double gross, double commission, double km})> rows =
        <({int daysAgo, double gross, double commission, double km})>[
      (daysAgo: 1, gross: 84, commission: 8.4, km: 7.2),
      (daysAgo: 2, gross: 46, commission: 4.6, km: 3.8),
      (daysAgo: 4, gross: 122, commission: 12.2, km: 13.4),
      (daysAgo: 6, gross: 58, commission: 5.8, km: 5.1),
      (daysAgo: 9, gross: 97, commission: 9.7, km: 9.6),
      (daysAgo: 12, gross: 63, commission: 6.3, km: 6.2),
      (daysAgo: 16, gross: 150, commission: 15, km: 17.5),
      (daysAgo: 23, gross: 71, commission: 7.1, km: 7.7),
      (daysAgo: 29, gross: 110, commission: 11, km: 11.3),
    ];
    for (int i = 0; i < rows.length; i++) {
      final DateTime at = now.subtract(Duration(days: rows[i].daysAgo, hours: 4));
      transactions.add(
        WalletTransaction(
          id: 'seed-earn-$i',
          type: WalletTransactionType.tripEarning,
          amount: rows[i].gross,
          distanceKm: rows[i].km,
          userId: captainId,
          createdAt: at,
          note: 'أرباح رحلة مكتملة',
        ),
      );
      transactions.add(
        WalletTransaction(
          id: 'seed-comm-$i',
          type: WalletTransactionType.commission,
          amount: -rows[i].commission,
          distanceKm: rows[i].km,
          userId: captainId,
          createdAt: at.add(const Duration(minutes: 1)),
          note: 'عمولة المنصة على الرحلة',
        ),
      );
    }
    transactions.addAll(<WalletTransaction>[
      WalletTransaction(
        id: 'seed-rider-topup',
        type: WalletTransactionType.topup,
        amount: 300,
        userId: riderId,
        createdAt: now.subtract(const Duration(days: 15, hours: 2)),
        note: 'إيداع فودافون كاش — تمت المراجعة',
      ),
      WalletTransaction(
        id: 'seed-rider-refund',
        type: WalletTransactionType.refund,
        amount: 35,
        userId: riderId,
        createdAt: now.subtract(const Duration(days: 9, hours: 5)),
        note: 'استرداد فرق رحلة',
      ),
      WalletTransaction(
        id: 'seed-rider-withdraw',
        type: WalletTransactionType.withdraw,
        amount: -150,
        userId: riderId,
        createdAt: now.subtract(const Duration(days: 4, hours: 1)),
        note: 'سحب إلى فودافون كاش',
      ),
    ]);
    transactions.sort((WalletTransaction a, WalletTransaction b) => b.createdAt.compareTo(a.createdAt));

    topUps.addAll(<TopUpRequest>[
      TopUpRequest(
        id: 'seed-topup-pending',
        userId: riderId,
        userName: 'أحمد محمود',
        provider: CashProvider.vodafoneCash,
        amount: 150,
        senderNumber: '01012345678',
        proofUrl: 'demo/proof-topup-pending',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
      TopUpRequest(
        id: 'seed-topup-approved',
        userId: riderId,
        userName: 'أحمد محمود',
        provider: CashProvider.vodafoneCash,
        amount: 300,
        senderNumber: '01012345678',
        proofUrl: 'demo/proof-topup-approved',
        createdAt: now.subtract(const Duration(days: 15, hours: 2)),
        status: PaymentRequestStatus.approved,
        reviewedAt: now.subtract(const Duration(days: 15, hours: 1)),
        reviewNote: 'تم التحقق من التحويل',
      ),
    ]);
    withdrawals.add(
      WithdrawalRequest(
        id: 'seed-withdraw-pending',
        userId: captainId,
        userName: 'كريم عبد التواب',
        provider: CashProvider.vodafoneCash,
        accountNumber: '01098765432',
        amount: 250,
        createdAt: now.subtract(const Duration(hours: 5)),
      ),
    );
  }

  double balanceFor(String? userId) =>
      userId == captainId ? walletBalance : riderWalletBalance;

  PayoutDetails? payoutFor(String userId) => payoutDetails[userId];

  void savePayout(String userId, PayoutDetails details) => payoutDetails[userId] = details;

  List<TopUpRequest> topUpsFor(String userId) =>
      topUps.where((TopUpRequest r) => r.userId == userId).toList(growable: false);

  List<WithdrawalRequest> withdrawalsFor(String userId) =>
      withdrawals.where((WithdrawalRequest r) => r.userId == userId).toList(growable: false);

  // ---------- school transport ----------

  void _seedSchoolTransport() {
    final DateTime now = DateTime.now();
    final DateTime monthStart = DateTime(now.year, now.month);
    final List<int> week = <int>[...schoolWeekdays];

    SchoolSubscription seat({
      required String id,
      required String childName,
      required String childGrade,
      required School school,
      required String pickup,
      required double pickupLat,
      required double pickupLng,
      required SchoolVehicle vehicle,
      required List<int> days,
      required String morning,
      String? evening,
      required bool roundTrip,
      required SchoolSubscriptionStatus status,
      required int daysAgo,
      String? captain,
      String? captainPhone,
      String? matronName,
      String? matronPhone,
    }) {
      final double km = schoolDistanceKm(
        fromLat: pickupLat,
        fromLng: pickupLng,
        toLat: school.lat,
        toLng: school.lng,
      );
      final SchoolQuote quote = SchoolPricing.quote(
        distanceKm: km,
        vehicle: vehicle,
        daysPerWeek: days.length,
        roundTrip: roundTrip,
      );
      return SchoolSubscription(
        id: id,
        guardianId: riderId,
        guardianName: 'أحمد محمود',
        guardianPhone: '01012345678',
        childName: childName,
        childGrade: childGrade,
        schoolId: school.id,
        schoolName: school.name,
        schoolArea: school.area,
        pickupAddress: pickup,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        distanceKm: double.parse(km.toStringAsFixed(1)),
        vehicle: vehicle,
        days: days,
        morningTime: morning,
        returnTime: evening,
        roundTrip: roundTrip,
        monthlyPrice: quote.monthly,
        startsOn: monthStart,
        createdAt: now.subtract(Duration(days: daysAgo)),
        status: status,
        captainId: captain == null ? null : captainId,
        captainName: captain,
        captainPhone: captainPhone,
        matronName: matronName,
        matronPhone: matronPhone,
      );
    }

    schoolSubscriptions.addAll(<SchoolSubscription>[
      seat(
        id: 'line-youssef',
        childName: 'يوسف أحمد',
        childGrade: 'الصف الثالث الابتدائي',
        school: schools.first,
        pickup: 'شارع 9، المعادي',
        pickupLat: 30.0120,
        pickupLng: 31.2450,
        vehicle: SchoolVehicle.van,
        days: week,
        morning: '06:45',
        evening: '14:30',
        roundTrip: true,
        status: SchoolSubscriptionStatus.active,
        daysAgo: 24,
        captain: captain.name,
        captainPhone: '01098765432',
        matronName: 'أمينة حسن',
        matronPhone: '01111222333',
      ),
      seat(
        id: 'line-malak',
        childName: 'ملك محمد',
        childGrade: 'KG 2',
        school: schools[1],
        pickup: 'عباس العقاد، مدينة نصر',
        pickupLat: 30.0602,
        pickupLng: 31.3301,
        vehicle: SchoolVehicle.sedan,
        days: <int>[6, 7, 1, 2, 3],
        morning: '07:00',
        evening: '14:00',
        roundTrip: true,
        status: SchoolSubscriptionStatus.pending,
        daysAgo: 2,
      ),
      seat(
        id: 'line-omar',
        childName: 'عمر سامي',
        childGrade: 'الصف الأول الإعدادي',
        school: schools[3],
        pickup: 'شارع الميرغني، مصر الجديدة',
        pickupLat: 30.0866,
        pickupLng: 31.3289,
        vehicle: SchoolVehicle.van,
        days: <int>[6, 7, 1, 2, 3, 4],
        morning: '06:30',
        evening: null,
        roundTrip: false,
        status: SchoolSubscriptionStatus.pending,
        daysAgo: 5,
      ),
    ]);
  }

  List<SchoolSubscription> subscriptionsForGuardian(String guardianId) =>
      schoolSubscriptions
          .where((SchoolSubscription s) => s.guardianId == guardianId)
          .toList(growable: false);

  SchoolSubscription addSchoolSubscription(SchoolSubscription draft) {
    schoolSubscriptions.insert(0, draft);
    return draft;
  }

  List<SchoolSubscription> availableSchoolLines() => schoolSubscriptions
      .where((SchoolSubscription s) => !s.hasCaptain && s.isLive)
      .toList(growable: false);

  List<SchoolSubscription> schoolRunsForCaptain(String id) => schoolSubscriptions
      .where((SchoolSubscription s) => s.captainId == id && s.isLive)
      .toList(growable: false);

  void acceptSchoolLine(String id, {required String captainId}) {
    final int index = schoolSubscriptions.indexWhere((SchoolSubscription s) => s.id == id);
    if (index < 0) return;
    final SchoolSubscription line = schoolSubscriptions[index];
    if (line.hasCaptain || !line.isLive) return;
    schoolSubscriptions[index] = line.copyWith(
      status: SchoolSubscriptionStatus.active,
      captainId: captainId,
      captainName: captain.name,
    );
  }

  void setSchoolStatus(String id, SchoolSubscriptionStatus status) {
    final int index = schoolSubscriptions.indexWhere((SchoolSubscription s) => s.id == id);
    if (index < 0) return;
    schoolSubscriptions[index] = schoolSubscriptions[index].copyWith(status: status);
  }

  // ---------- school children, bills and attendance ----------

  static String attendanceKey(String studentId, DateTime day) =>
      '$studentId|${day.year}-${day.month}-${day.day}';

  void _seedSchoolChildren() {
    final DateTime now = DateTime.now();
    final DateTime today = dateOnly(now);

    students.addAll(<Student>[
      Student(
        id: 'stu-youssef',
        guardianId: riderId,
        lineId: 'line-youssef',
        schoolId: 'school-nile',
        schoolName: schools.first.name,
        name: 'يوسف أحمد',
        grade: 'الصف الثالث الابتدائي',
        birthDate: DateTime(now.year - 8, 4, 12),
        gender: 'male',
        bloodType: 'O+',
        medicalNotes: 'حساسية من الفول السوداني — لا يأكل من مقصف المدرسة.',
        pickupAddress: 'شارع 9، المعادي',
        pickupLat: 30.0120,
        pickupLng: 31.2450,
        emergencyContacts: const <EmergencyContact>[
          EmergencyContact(name: 'أحمد محمود', phone: '01012345678', relation: 'الأب'),
          EmergencyContact(name: 'منى سامي', phone: '01112223344', relation: 'الأم'),
        ],
        createdAt: now.subtract(const Duration(days: 24)),
      ),
      Student(
        id: 'stu-sara',
        guardianId: riderId,
        lineId: 'line-youssef',
        schoolId: 'school-nile',
        schoolName: schools.first.name,
        name: 'سارة أحمد',
        grade: 'KG 2',
        birthDate: DateTime(now.year - 5, 9, 3),
        gender: 'female',
        bloodType: 'A+',
        pickupAddress: 'شارع 9، المعادي',
        pickupLat: 30.0120,
        pickupLng: 31.2450,
        emergencyContacts: const <EmergencyContact>[
          EmergencyContact(name: 'أحمد محمود', phone: '01012345678', relation: 'الأب'),
        ],
        createdAt: now.subtract(const Duration(days: 24)),
      ),
      Student(
        id: 'stu-malak',
        guardianId: riderId,
        lineId: 'line-malak',
        schoolId: 'school-mostakbal',
        schoolName: schools[1].name,
        name: 'ملك محمد',
        grade: 'KG 2',
        pickupAddress: 'عباس العقاد، مدينة نصر',
        pickupLat: 30.0602,
        pickupLng: 31.3301,
        emergencyContacts: const <EmergencyContact>[
          EmergencyContact(name: 'محمد علي', phone: '01223334455', relation: 'الأب'),
        ],
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      Student(
        id: 'stu-omar',
        guardianId: riderId,
        lineId: 'line-omar',
        schoolId: 'school-andalus',
        schoolName: schools[3].name,
        name: 'عمر سامي',
        grade: 'الصف الأول الإعدادي',
        bloodType: 'B-',
        pickupAddress: 'شارع الميرغني، مصر الجديدة',
        pickupLat: 30.0866,
        pickupLng: 31.3289,
        emergencyContacts: const <EmergencyContact>[
          EmergencyContact(name: 'سامي فؤاد', phone: '01555667788', relation: 'الأب'),
        ],
        createdAt: now.subtract(const Duration(days: 5)),
      ),
    ]);

    schoolInvoices.addAll(<SchoolInvoice>[
      SchoolInvoice(
        id: 'inv-youssef-nov',
        studentId: 'stu-youssef',
        guardianId: riderId,
        studentName: 'يوسف أحمد',
        schoolName: schools.first.name,
        period: InvoicePeriod.monthly,
        amount: 960,
        discount: 96,
        total: 864,
        status: InvoiceStatus.pending,
        dueDate: today.add(const Duration(days: 5)),
      ),
      SchoolInvoice(
        id: 'inv-sara-nov',
        studentId: 'stu-sara',
        guardianId: riderId,
        studentName: 'سارة أحمد',
        schoolName: schools.first.name,
        period: InvoicePeriod.monthly,
        amount: 960,
        discount: 96,
        total: 864,
        status: InvoiceStatus.pending,
        dueDate: today.add(const Duration(days: 5)),
      ),
      SchoolInvoice(
        id: 'inv-omar-oct',
        studentId: 'stu-omar',
        guardianId: riderId,
        studentName: 'عمر سامي',
        schoolName: schools[3].name,
        period: InvoicePeriod.monthly,
        amount: 900,
        discount: 0,
        total: 900,
        status: InvoiceStatus.pending,
        dueDate: today.subtract(const Duration(days: 6)),
      ),
      SchoolInvoice(
        id: 'inv-youssef-oct',
        studentId: 'stu-youssef',
        guardianId: riderId,
        studentName: 'يوسف أحمد',
        schoolName: schools.first.name,
        period: InvoicePeriod.monthly,
        amount: 864,
        discount: 0,
        total: 864,
        status: InvoiceStatus.paid,
        dueDate: today.subtract(const Duration(days: 22)),
        paidAt: now.subtract(const Duration(days: 20)),
        paymentMethod: 'wallet',
      ),
    ]);

    absenceReports.add(
      AbsenceReport(
        id: 'abs-omar-1',
        studentId: 'stu-omar',
        guardianId: riderId,
        date: today.subtract(const Duration(days: 3)),
        reason: AbsenceReason.sick,
        notes: 'ارتفاع حرارة — راحة يومين بأمر الطبيب.',
        createdAt: now.subtract(const Duration(days: 3)),
      ),
    );

    schoolAttendance[attendanceKey('stu-youssef', today)] =
        SchoolAttendanceStatus.pickedUp;
    schoolAttendance[attendanceKey('stu-omar', today)] = SchoolAttendanceStatus.absent;

    parentMessages.addAll(<ParentMessage>[
      ParentMessage(
        id: 'pm-1',
        lineId: 'line-youssef',
        senderName: 'أمينة حسن',
        body: 'صباح الخير، الحافلة وصلت شارع ٩ الساعة ٦:٤٠.',
        mine: false,
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      ParentMessage(
        id: 'pm-2',
        lineId: 'line-youssef',
        senderName: 'أحمد محمود',
        body: 'تمام، يوسف نازل حالًا. شكرًا.',
        mine: true,
        createdAt: now.subtract(const Duration(hours: 2, minutes: 50)),
      ),
      ParentMessage(
        id: 'pm-3',
        lineId: 'line-youssef',
        senderName: 'أمينة حسن',
        body: 'وصل الحافلة المدرسة ٧:٢٠. سارة معايا في نفس الخط.',
        mine: false,
        createdAt: now.subtract(const Duration(hours: 2, minutes: 20)),
      ),
    ]);
  }

  List<Student> studentsForGuardian(String guardianId) => students
      .where((Student student) => student.guardianId == guardianId && student.active)
      .toList(growable: false);

  List<Student> studentsForLine(String lineId) => students
      .where((Student student) => student.lineId == lineId && student.active)
      .toList(growable: false);

  Student? studentById(String id) {
    for (final Student student in students) {
      if (student.id == id) return student;
    }
    return null;
  }

  Student addStudent(Student student) {
    students.insert(0, student);
    return student;
  }

  SchoolSubscription? schoolLineById(String id) {
    for (final SchoolSubscription line in schoolSubscriptions) {
      if (line.id == id) return line;
    }
    return null;
  }

  List<SchoolInvoice> invoicesForGuardian(String guardianId) {
    final List<SchoolInvoice> mine = schoolInvoices
        .where((SchoolInvoice invoice) => invoice.guardianId == guardianId)
        .toList();
    mine.sort((SchoolInvoice a, SchoolInvoice b) => b.dueDate.compareTo(a.dueDate));
    return mine;
  }

  SchoolInvoice markInvoicePaid(String id, {required String method}) {
    final int index = schoolInvoices.indexWhere((SchoolInvoice invoice) => invoice.id == id);
    if (index < 0) return schoolInvoices.first;
    final SchoolInvoice paid = schoolInvoices[index].copyWith(
      status: InvoiceStatus.paid,
      paidAt: DateTime.now(),
      paymentMethod: method,
    );
    schoolInvoices[index] = paid;
    return paid;
  }

  List<AbsenceReport> absencesForGuardian(String guardianId) {
    final List<AbsenceReport> mine = absenceReports
        .where((AbsenceReport report) => report.guardianId == guardianId)
        .toList();
    mine.sort((AbsenceReport a, AbsenceReport b) => b.date.compareTo(a.date));
    return mine;
  }

  AbsenceReport? latestAbsenceFor(String studentId) {
    AbsenceReport? latest;
    for (final AbsenceReport report in absenceReports) {
      if (report.studentId != studentId) continue;
      if (latest == null || report.date.isAfter(latest.date)) latest = report;
    }
    return latest;
  }

  AbsenceReport addAbsenceReport(AbsenceReport report) {
    final int index = absenceReports.indexWhere((AbsenceReport existing) =>
        existing.studentId == report.studentId && dateOnly(existing.date) == dateOnly(report.date));
    if (index >= 0) {
      absenceReports[index] = report;
      return report;
    }
    absenceReports.insert(0, report);
    return report;
  }

  SchoolAttendanceStatus attendanceFor(String studentId, DateTime day) =>
      schoolAttendance[attendanceKey(studentId, day)] ?? SchoolAttendanceStatus.pending;

  void markAttendance(String studentId, DateTime day, SchoolAttendanceStatus status) {
    schoolAttendance[attendanceKey(studentId, day)] = status;
  }

  List<ParentMessage> parentMessagesFor(String lineId) => parentMessages
      .where((ParentMessage message) => message.lineId == lineId)
      .toList(growable: false);

  ParentMessage sendParentMessage({
    required String lineId,
    required String senderName,
    required String body,
  }) {
    final ParentMessage message = ParentMessage(
      id: 'pm-${DateTime.now().microsecondsSinceEpoch}',
      lineId: lineId,
      senderName: senderName,
      body: body,
      mine: true,
      createdAt: DateTime.now(),
    );
    parentMessages.add(message);
    return message;
  }

  TopUpRequest submitTopUp({
    required String userId,
    required String userName,
    required CashProvider provider,
    required double amount,
    required String senderNumber,
    required String proofUrl,
  }) {
    final TopUpRequest request = TopUpRequest(
      id: 'tu-${DateTime.now().microsecondsSinceEpoch}',
      userId: userId,
      userName: userName,
      provider: provider,
      amount: amount,
      senderNumber: senderNumber,
      proofUrl: proofUrl,
      createdAt: DateTime.now(),
    );
    topUps.insert(0, request);
    return request;
  }

  /// Admin approval: credits the wallet and writes the matching transaction.
  void approveTopUp(String id, {String? note}) {
    final int index = topUps.indexWhere((TopUpRequest r) => r.id == id);
    if (index < 0 || topUps[index].status != PaymentRequestStatus.pending) return;
    final TopUpRequest request = topUps[index].copyWith(
      status: PaymentRequestStatus.approved,
      reviewNote: note ?? 'تم التحقق من إيصال التحويل',
      reviewedAt: DateTime.now(),
    );
    topUps[index] = request;
    _credit(request.userId, request.amount);
    transactions.insert(
      0,
      WalletTransaction(
        id: 'tx-topup-${request.id}',
        type: WalletTransactionType.topup,
        amount: request.amount,
        userId: request.userId,
        createdAt: DateTime.now(),
        note: 'إيداع ${request.provider.label} — ${request.senderNumber}',
      ),
    );
  }

  void rejectTopUp(String id, {String? note}) {
    final int index = topUps.indexWhere((TopUpRequest r) => r.id == id);
    if (index < 0 || topUps[index].status != PaymentRequestStatus.pending) return;
    topUps[index] = topUps[index].copyWith(
      status: PaymentRequestStatus.rejected,
      reviewNote: note ?? 'لم يتم العثور على التحويل',
      reviewedAt: DateTime.now(),
    );
  }

  WithdrawalRequest requestWithdrawal({
    required String userId,
    required String userName,
    required CashProvider provider,
    required String accountNumber,
    required double amount,
  }) {
    final WithdrawalRequest request = WithdrawalRequest(
      id: 'wd-${DateTime.now().microsecondsSinceEpoch}',
      userId: userId,
      userName: userName,
      provider: provider,
      accountNumber: accountNumber,
      amount: amount,
      createdAt: DateTime.now(),
    );
    withdrawals.insert(0, request);
    return request;
  }

  void approveWithdrawal(String id, {String? note}) {
    final int index = withdrawals.indexWhere((WithdrawalRequest r) => r.id == id);
    if (index < 0 || withdrawals[index].status != PaymentRequestStatus.pending) return;
    final WithdrawalRequest request = withdrawals[index];
    if (balanceFor(request.userId) < request.amount) return;
    withdrawals[index] = request.copyWith(
      status: PaymentRequestStatus.approved,
      reviewNote: note ?? 'تم تحويل المبلغ',
      reviewedAt: DateTime.now(),
    );
    _debit(request.userId, request.amount);
    transactions.insert(
      0,
      WalletTransaction(
        id: 'tx-withdraw-${request.id}',
        type: WalletTransactionType.withdraw,
        amount: -request.amount,
        userId: request.userId,
        createdAt: DateTime.now(),
        note: 'سحب إلى ${request.provider.label} — ${request.accountNumber}',
      ),
    );
  }

  void rejectWithdrawal(String id, {String? note}) {
    final int index = withdrawals.indexWhere((WithdrawalRequest r) => r.id == id);
    if (index < 0 || withdrawals[index].status != PaymentRequestStatus.pending) return;
    withdrawals[index] = withdrawals[index].copyWith(
      status: PaymentRequestStatus.rejected,
      reviewNote: note ?? 'تعذّر التحويل — تحقق من رقم المحفظة',
      reviewedAt: DateTime.now(),
    );
  }

  void _credit(String userId, double amount) {
    if (userId == captainId) {
      walletBalance += amount;
    } else {
      riderWalletBalance += amount;
    }
  }

  void _debit(String userId, double amount) {
    if (userId == captainId) {
      walletBalance -= amount;
    } else {
      riderWalletBalance -= amount;
    }
  }

  /// Daily breakdown for the wallet report screen (demo mirror of wallet_report).
  WalletReport reportFor(String userId, DateTime from, DateTime to) {
    final Map<DateTime, WalletReportDay> byDay = <DateTime, WalletReportDay>{};
    DateTime dayOf(DateTime value) => DateTime(value.year, value.month, value.day);
    final DateTime start = dayOf(from);
    final DateTime end = dayOf(to).add(const Duration(days: 1));
    for (final WalletTransaction tx in transactions) {
      if (tx.userId != null && tx.userId != userId) continue;
      if (tx.createdAt.isBefore(start) || !tx.createdAt.isBefore(end)) continue;
      final DateTime day = dayOf(tx.createdAt);
      final WalletReportDay base = byDay[day] ?? WalletReportDay(day: day);
      byDay[day] = switch (tx.type) {
        WalletTransactionType.tripEarning =>
          base.merge(trips: 1, distanceKm: tx.distanceKm ?? 0, gross: tx.amount),
        WalletTransactionType.commission => base.merge(commission: tx.amount.abs()),
        WalletTransactionType.topup => base.merge(topUps: tx.amount),
        WalletTransactionType.withdraw => base.merge(withdrawals: tx.amount.abs()),
        WalletTransactionType.refund => base.merge(topUps: tx.amount),
        WalletTransactionType.adjustment => tx.amount >= 0
            ? base.merge(topUps: tx.amount)
            : base.merge(withdrawals: tx.amount.abs()),
      };
    }
    final List<WalletReportDay> days = byDay.values.toList()
      ..sort((WalletReportDay a, WalletReportDay b) => b.day.compareTo(a.day));
    return WalletReport(from: from, to: to, days: days);
  }

  // ---------- news feed ----------

  void _seedNews() {
    final DateTime now = DateTime.now();
    newsPosts.addAll(<NewsPost>[
      NewsPost(
        id: 'news-1',
        title: 'الشحن بفودافون كاش واتصالات كاش أصبح متاحًا',
        body:
            'تقدر تشحن محفظتك بتحويل يدوي إلى رقم المنصة، وترفع صورة التحويل. الإدارة تراجع الطلب وتضيف الرصيد خلال دقائق. الشحن متاح للعملاء والكباتن، ونفس الرصيد يُستخدم لدفع الرحلات أو لاستلام المكافآت.',
        authorName: 'إدارة عمهم',
        createdAt: now.subtract(const Duration(hours: 3)),
        pinned: true,
      ),
      NewsPost(
        id: 'news-2',
        title: 'مكافأة 50 ج.م لأول 10 رحلات هذا الأسبوع',
        body:
            'كل كابتن يكمل 10 رحلات بين السبت والجمعة يحصل على 50 ج.م تُضاف تلقائيًا إلى محفظته. المكافأة تُحتسب من الرحلات المكتملة فقط، وتظهر في تقرير الأرباح اليومي.',
        authorName: 'إدارة عمهم',
        createdAt: now.subtract(const Duration(days: 1, hours: 2)),
      ),
      NewsPost(
        id: 'news-3',
        title: 'مناطق محلك الجديدة: فيصل والمعادي',
        body:
            'وصل محلك إلى فيصل والمعادي. اختار منطقتك من الرئيسية، وهتلاقي التبويب ظاهر مع رسوم توصيل وحد أدنى واضحين قبل الطلب. التوصيل داخل نفس المنطقة فقط.',
        authorName: 'فريق طازة',
        createdAt: now.subtract(const Duration(days: 2, hours: 6)),
      ),
    ]);
    newsLikes['news-1'] = <String>{
      'u1', 'u2', 'u3', 'u4', 'u5', 'u6', 'u7', 'u8', 'u9', 'u10', 'u11', 'u12',
    };
    newsLikes['news-2'] = <String>{'u1', 'u3', 'u5', 'u7', 'u9'};
    newsLikes['news-3'] = <String>{'u2', 'u4', 'u6'};
    newsComments['news-1'] = <NewsComment>[
      NewsComment(
        id: 'nc-1',
        postId: 'news-1',
        authorName: 'كريم عبد التواب',
        authorRole: 'captain',
        body: 'جربت الإيداع أمس ووصل الرصيد بعد المراجعة. شكرًا للتوضيح.',
        createdAt: now.subtract(const Duration(hours: 2)),
      ),
      NewsComment(
        id: 'nc-2',
        postId: 'news-1',
        authorName: 'منى س.',
        authorRole: 'rider',
        body: 'هل الحد الأدنى للإيداع 50 جنيه؟',
        createdAt: now.subtract(const Duration(hours: 1, minutes: 20)),
      ),
    ];
    newsComments['news-2'] = <NewsComment>[
      NewsComment(
        id: 'nc-3',
        postId: 'news-2',
        authorName: 'حسن ع.',
        authorRole: 'captain',
        body: 'المكافأة بتتحسب من الرحلات المكتملة ولا الملغية؟',
        createdAt: now.subtract(const Duration(hours: 20)),
      ),
    ];
    newsComments['news-3'] = <NewsComment>[];
  }

  List<NewsPost> newsFeedFor(String userId) {
    final List<NewsPost> feed = newsPosts
        .map(
          (NewsPost post) => post.copyWith(
            likes: newsLikes[post.id]?.length ?? 0,
            commentsCount: newsComments[post.id]?.length ?? 0,
            likedByMe: newsLikes[post.id]?.contains(userId) ?? false,
          ),
        )
        .toList();
    feed.sort((NewsPost a, NewsPost b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    return feed;
  }

  void toggleNewsLike(String postId, String userId) {
    final Set<String> likes = newsLikes[postId] ?? <String>{};
    if (!likes.remove(userId)) likes.add(userId);
    newsLikes[postId] = likes;
  }

  NewsComment addNewsComment({
    required String postId,
    required String userId,
    required String authorName,
    required String authorRole,
    required String body,
  }) {
    final NewsComment comment = NewsComment(
      id: 'nc-${DateTime.now().microsecondsSinceEpoch}',
      postId: postId,
      authorName: authorName.isEmpty ? 'مستخدم' : authorName,
      authorRole: authorRole,
      body: body,
      createdAt: DateTime.now(),
    );
    newsComments.putIfAbsent(postId, () => <NewsComment>[]).add(comment);
    return comment;
  }

  // ---------- captain side ----------
  /// The demo twin of `dismiss_request`: the card leaves this captain's board
  /// and stays out until the demo store is rebuilt.
  void hideRequest(String requestId) {
    requests.removeWhere((RideRequest r) => r.id == requestId);
  }

  void setActive(bool active) {
    captain = CaptainProfile(
      userId: captain.userId,
      name: captain.name,
      photoUrl: captain.photoUrl,
      phone: captain.phone,
      rating: captain.rating,
      tripsCount: captain.tripsCount,
      complaintsCount: captain.complaintsCount,
      experienceYears: captain.experienceYears,
      active: active,
      lat: captain.lat,
      lng: captain.lng,
      docsVerified: captain.docsVerified,
      level: captain.level,
      vehicle: captain.vehicle,
    );
    _captainCtrl.add(captain);
  }

  void submitOffer(String requestId, double price, {int eta = 8}) {
    offers.insert(
      0,
      DriverOffer(
        id: 'o-captain-$requestId',
        requestId: requestId,
        captainId: captainId,
        price: price,
        etaMinutes: eta,
        createdAt: DateTime.now(),
        captainName: captain.name,
        captainRating: captain.rating,
        captainTrips: captain.tripsCount,
        vehicleLabel: captain.vehicle?.summary,
      ),
    );
    _emitOffers();
  }

  void acceptDirect(String requestId) {
    final int index = requests.indexWhere((RideRequest r) => r.id == requestId);
    if (index < 0) return;
    final RideRequest request = requests[index];
    requests[index] = request.copyWith(status: RequestStatus.accepted);
    final Trip trip = Trip(
      id: 't-$requestId',
      requestId: requestId,
      captainId: captainId,
      status: TripStatus.arriving,
      finalPrice: request.offeredPrice,
      distanceKm: request.distanceKm,
      durationMin: request.durationMin,
      acceptedAt: DateTime.now(),
      captain: CaptainInfo(id: captainId, name: captain.name, phone: captain.phone),
      riderName: request.riderName,
      pickupAddress: request.pickup.address,
      dropAddress: request.dropoff?.address,
      serviceName: request.serviceName,
      notes: request.notes,
    );
    trips.insert(0, trip);
    _emitRequests();
    _emitTrip(trip);
  }

  // ---------- market ----------
  MarketOrder placeMarketOrder({
    required MarketCart cart,
    required String address,
    required GeoPoint point,
    double deliveryFee = AppConfig.marketDeliveryFee,
    String? promoCode,
    double discount = 0,
  }) {
    final double subtotal = cart.subtotal;
    final double total = subtotal + deliveryFee - discount;
    final String orderId = 'mo-${DateTime.now().millisecondsSinceEpoch}';
    final RideRequest request = RideRequest(
      id: 'r-$orderId',
      riderId: riderId,
      serviceTypeId: 'market',
      pickup: const GeoPoint(lat: 30.0444, lng: 31.2357, address: 'فرع ماركت طازة - وسط البلد'),
      dropoff: point.copyWith(address: address),
      distanceKm: 3.2,
      durationMin: 12,
      suggestedPrice: deliveryFee,
      riderPrice: deliveryFee,
      status: RequestStatus.searching,
      createdAt: DateTime.now(),
      serviceName: 'ماركت طازة',
      marketOrderId: orderId,
      deliveryFee: deliveryFee,
      itemsSummary: cart.items.map((CartLine l) => '${l.product.name} × ${l.qty}').join('، '),
    );
    final MarketOrder order = MarketOrder(
      id: orderId,
      userId: riderId,
              subtotal: subtotal,
        deliveryFee: deliveryFee,
      discountAmount: discount,
      total: total,
      requestId: request.id,
      items: cart.items
          .map(
            (CartLine line) => MarketOrderItem(
              id: '${line.product.id}-$orderId',
              productId: line.product.id,
              name: line.product.name,
              qty: line.qty,
              unitPrice: line.product.finalPrice,
            ),
          )
          .toList(),
      createdAt: DateTime.now(),
      promoCode: promoCode,
    );
    marketOrders.insert(0, order);
    createRequest(request);
    return order;
  }

  void addComplaint(Complaint complaint) => complaints.insert(0, complaint);

  void markNotificationRead(String id) {
    final int index = notifications.indexWhere((AppNotification n) => n.id == id);
    if (index >= 0) {
      notifications[index] = AppNotification(
        id: notifications[index].id,
        title: notifications[index].title,
        body: notifications[index].body,
        createdAt: notifications[index].createdAt,
        readAt: DateTime.now(),
      );
    }
  }

  void _emitRequests() {
    if (!_requestCtrl.isClosed) _requestCtrl.add(List<RideRequest>.unmodifiable(requests));
  }

  void _emitOffers() {
    if (!_offerCtrl.isClosed) _offerCtrl.add(List<DriverOffer>.unmodifiable(offers));
  }

  void _emitTrip(Trip? trip) {
    if (!_tripCtrl.isClosed) _tripCtrl.add(trip);
  }

  void dispose() {
    _moveTimer?.cancel();
    _requestCtrl.close();
    _offerCtrl.close();
    _tripCtrl.close();
    _locationCtrl.close();
    _captainCtrl.close();
  }
}
