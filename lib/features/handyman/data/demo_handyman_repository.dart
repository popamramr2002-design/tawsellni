import '../domain/entities/handyman_models.dart';
import 'handyman_repository.dart';

/// Seeded صنايعي data, used until the handyman tables exist.
///
/// The same shape the grocery and market demo repositories use: realistic rows
/// so the screens can be judged, and one instance for the whole app so the
/// availability switch, a price edit and a request the customer just sent all
/// survive a screen being popped.
class DemoHandymanRepository implements HandymanRepository {
  DemoHandymanRepository._();

  static final DemoHandymanRepository instance = DemoHandymanRepository._();

  /// The handyman whose profile the provider screens edit, until a handyman can
  /// sign in and be recognised.
  static const String meId = 'hm-mahmoud';

  static const List<HandymanTrade> _trades = <HandymanTrade>[
    HandymanTrade(id: 'plumbing', nameKey: 'tradePlumbing', icon: 'plumbing'),
    HandymanTrade(id: 'electrical', nameKey: 'tradeElectrical', icon: 'electrical'),
    HandymanTrade(id: 'ac', nameKey: 'tradeAc', icon: 'ac'),
    HandymanTrade(id: 'carpentry', nameKey: 'tradeCarpentry', icon: 'carpentry'),
    HandymanTrade(id: 'aluminium', nameKey: 'tradeAluminium', icon: 'aluminium'),
    HandymanTrade(id: 'painting', nameKey: 'tradePainting', icon: 'painting'),
  ];

  static final List<Handyman> _handymen = <Handyman>[
    Handyman(
      id: meId,
      name: 'محمود عبد الله',
      tradeId: 'plumbing',
      rating: 4.8,
      jobsDone: 132,
      minPrice: 150,
      maxPrice: 400,
      areas: <String>['المهندسين', 'الدقي', 'العجوزة'],
      available: true,
      bio: 'سباك خبرة ١٢ سنة في السباكة الداخلية وتسليك المواسير. بشتغل بالفاتورة وبضمان أسبوع على الشغل.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-m1',
          title: 'تسليك مواسير المطبخ',
          area: 'المهندسين',
          price: 320,
          date: DateTime(2026, 12, 9),
        ),
        HandymanWork(
          id: 'w-m2',
          title: 'تغيير خلاط حوض الحمام',
          area: 'الدقي',
          price: 180,
          date: DateTime(2026, 11, 27),
        ),
        HandymanWork(
          id: 'w-m3',
          title: 'تركيب سخان غاز ١٠ لتر',
          area: 'العجوزة',
          price: 400,
          date: DateTime(2026, 11, 11),
        ),
      ],
    ),
    Handyman(
      id: 'hm-sayed',
      name: 'سيد رجب',
      tradeId: 'electrical',
      rating: 4.6,
      jobsDone: 98,
      minPrice: 120,
      maxPrice: 350,
      areas: <String>['فيصل', 'الهرم', 'الطالبية'],
      available: true,
      bio: 'كهربائي منازل: لوحات، خطوط جديدة، وإصلاح أعطال النور. بشتغل بعد الظهر لحد بالليل.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-s1',
          title: 'تركيب لوحة كهرباء لشقة',
          area: 'الهرم',
          price: 350,
          date: DateTime(2026, 12, 3),
        ),
        HandymanWork(
          id: 'w-s2',
          title: 'إصلاح عطل في غرفة النوم',
          area: 'فيصل',
          price: 140,
          date: DateTime(2026, 11, 19),
        ),
      ],
    ),
    Handyman(
      id: 'hm-hassan',
      name: 'حسن الشريف',
      tradeId: 'ac',
      rating: 4.9,
      jobsDone: 210,
      minPrice: 250,
      maxPrice: 700,
      areas: <String>['مدينة نصر', 'مصر الجديدة', 'المعادي'],
      available: false,
      bio: 'تكييفات وتبريد: تركيب، شحن فريون، وتنظيف عميق. شغلانه بميعاد محدد.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-h1',
          title: 'شحن فريون تكييف ١.٥ حصان',
          area: 'مدينة نصر',
          price: 450,
          date: DateTime(2026, 12, 12),
        ),
        HandymanWork(
          id: 'w-h2',
          title: 'فك وتركيب تكييف شباك',
          area: 'المعادي',
          price: 600,
          date: DateTime(2026, 11, 30),
        ),
      ],
    ),
    Handyman(
      id: 'hm-ahmed',
      name: 'أحمد فتحي',
      tradeId: 'carpentry',
      rating: 4.5,
      jobsDone: 76,
      minPrice: 200,
      maxPrice: 600,
      areas: <String>['شبرا', 'روض الفرج', 'الزاوية'],
      available: true,
      bio: 'نجارة موبيليا وأبواب، وتعديل مقاسات. بقيس وأسعّر قبل ما أبدأ.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-a1',
          title: 'تعديل باب شقة',
          area: 'شبرا',
          price: 300,
          date: DateTime(2026, 11, 24),
        ),
      ],
    ),
    Handyman(
      id: 'hm-khaled',
      name: 'خالد منصور',
      tradeId: 'aluminium',
      rating: 4.3,
      jobsDone: 54,
      minPrice: 300,
      maxPrice: 900,
      areas: <String>['6 أكتوبر', 'الشيخ زايد'],
      available: true,
      bio: 'ألوميتال وشبابيك ومطابخ. المقاسات بالزيارة، والسعر بالمتر.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-k1',
          title: 'تركيب شبك منيوم للبلكونة',
          area: 'الشيخ زايد',
          price: 850,
          date: DateTime(2026, 11, 16),
        ),
      ],
    ),
    Handyman(
      id: 'hm-ibrahim',
      name: 'إبراهيم صابر',
      tradeId: 'painting',
      rating: 4.7,
      jobsDone: 120,
      minPrice: 180,
      maxPrice: 500,
      areas: <String>['المعادي', 'دار السلام', 'حلوان'],
      available: false,
      bio: 'دهانات بلاستيك وزيت، ومعجون وتأسيس. الشغل بالمتر للمساحات الكبيرة.',
      work: <HandymanWork>[
        HandymanWork(
          id: 'w-i1',
          title: 'دهان أوضة أطفال',
          area: 'المعادي',
          price: 420,
          date: DateTime(2026, 12, 1),
        ),
        HandymanWork(
          id: 'w-i2',
          title: 'معجون وتأسيس طرقة',
          area: 'دار السلام',
          price: 260,
          date: DateTime(2026, 11, 8),
        ),
      ],
    ),
  ];

  static final List<HandymanJobRequest> _requests = <HandymanJobRequest>[
    HandymanJobRequest(
      id: 'req-seed-1',
      handymanId: meId,
      handymanName: 'محمود عبد الله',
      description: 'الحنفية في الحمام بتنقط من تحت وفيه رشة مياه على الحيطة.',
      address: '١٢ شارع مصدق، الدور الرابع، المهندسين',
      whenLabel: 'النهارده',
      createdAt: DateTime(2026, 12, 22, 10, 30),
      budget: 250,
    ),
  ];

  @override
  Future<List<HandymanTrade>> trades() async => <HandymanTrade>[
        for (final HandymanTrade trade in _trades)
          trade.copyWith(
            handymenCount:
                _handymen.where((Handyman h) => h.tradeId == trade.id).length,
          ),
      ];

  @override
  Future<List<Handyman>> handymen({String? tradeId}) async {
    final List<Handyman> list = _handymen
        .where((Handyman h) => tradeId == null || h.tradeId == tradeId)
        .toList();
    // Whoever can come today first, then the better rating: the list is a
    // shortlist to act on, not a directory.
    list.sort((Handyman a, Handyman b) {
      if (a.available != b.available) return a.available ? -1 : 1;
      return b.rating.compareTo(a.rating);
    });
    return list;
  }

  @override
  Future<Handyman?> handyman(String id) async {
    for (final Handyman h in _handymen) {
      if (h.id == id) return h;
    }
    return null;
  }

  @override
  Future<Handyman?> myProfile() => handyman(meId);

  @override
  Future<Handyman> updateProfile({
    double? minPrice,
    double? maxPrice,
    List<String>? areas,
    bool? available,
  }) async {
    final int index = _handymen.indexWhere((Handyman h) => h.id == meId);
    if (index < 0) throw const HandymanException(HandymanFailure.notFound);
    final Handyman updated = _handymen[index].copyWith(
      minPrice: minPrice,
      maxPrice: maxPrice,
      areas: areas,
      available: available,
    );
    _handymen[index] = updated;
    return updated;
  }

  @override
  Future<HandymanJobRequest> requestJob(HandymanRequestDraft draft) async {
    final String description = draft.description.trim();
    final String address = draft.address.trim();
    if (description.isEmpty || address.isEmpty) {
      throw const HandymanException(HandymanFailure.invalidDraft);
    }
    final Handyman? target = await handyman(draft.handymanId);
    if (target == null) throw const HandymanException(HandymanFailure.notFound);
    final HandymanJobRequest request = HandymanJobRequest(
      id: 'req-${DateTime.now().microsecondsSinceEpoch}',
      handymanId: target.id,
      handymanName: target.name,
      description: description,
      address: address,
      whenLabel: draft.whenLabel,
      createdAt: DateTime.now(),
      budget: draft.budget,
    );
    _requests.insert(0, request);
    return request;
  }

  @override
  Future<List<HandymanJobRequest>> incomingRequests() async =>
      _requests.where((HandymanJobRequest r) => r.handymanId == meId).toList();

  @override
  Future<HandymanJobRequest> respondToRequest(String id, {required bool accept}) async {
    final int index = _requests.indexWhere((HandymanJobRequest r) => r.id == id);
    if (index < 0) throw const HandymanException(HandymanFailure.notFound);
    final HandymanJobRequest updated = _requests[index].copyWith(accepted: accept);
    _requests[index] = updated;
    return updated;
  }
}
