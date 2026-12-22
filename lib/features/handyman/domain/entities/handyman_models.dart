/// One trade a handyman works in.
///
/// The name is an ARB key, not Arabic text: the list of trades comes from the
/// backend later, and a translated label belongs in the translation files even
/// when the row is seeded.
class HandymanTrade {
  const HandymanTrade({
    required this.id,
    required this.nameKey,
    required this.icon,
    this.handymenCount = 0,
  });

  /// `plumbing`, `electrical`, … — the value the backend will store.
  final String id;

  /// ARB key for the trade's name.
  final String nameKey;

  /// Icon token, mapped to an [IconData] in the widget layer so the domain
  /// stays free of Flutter types.
  final String icon;

  /// How many handymen offer this trade right now.
  final int handymenCount;

  HandymanTrade copyWith({int? handymenCount}) => HandymanTrade(
        id: id,
        nameKey: nameKey,
        icon: icon,
        handymenCount: handymenCount ?? this.handymenCount,
      );
}

/// One finished job on a handyman's profile: the proof of work a customer reads
/// before choosing him.
class HandymanWork {
  const HandymanWork({
    required this.id,
    required this.title,
    required this.area,
    required this.price,
    required this.date,
    this.photoUrl,
  });

  final String id;

  /// What the job was, in the customer's words ("تسليك مواسير الحمام").
  final String title;
  final String area;

  /// What the customer paid, so a price range is backed by real jobs.
  final double price;
  final DateTime date;

  /// The photo the handyman attached. Null until photo storage exists, and the
  /// tile falls back to the trade glyph instead of a broken image.
  final String? photoUrl;
}

/// A handyman as a customer sees him.
class Handyman {
  const Handyman({
    required this.id,
    required this.name,
    required this.tradeId,
    required this.rating,
    required this.jobsDone,
    required this.minPrice,
    required this.maxPrice,
    required this.areas,
    required this.available,
    required this.bio,
    required this.work,
  });

  final String id;
  final String name;
  final String tradeId;

  /// 0 to 5, one decimal.
  final double rating;

  /// Finished jobs, which is what the rating is computed from.
  final int jobsDone;

  /// The visit price range he quotes: from [minPrice] to [maxPrice].
  final double minPrice;
  final double maxPrice;

  /// The areas he covers, as the admin/backend spells them.
  final List<String> areas;

  /// Whether he takes new jobs today.
  final bool available;

  final String bio;

  /// His finished jobs, newest first.
  final List<HandymanWork> work;

  Handyman copyWith({
    double? minPrice,
    double? maxPrice,
    List<String>? areas,
    bool? available,
  }) =>
      Handyman(
        id: id,
        name: name,
        tradeId: tradeId,
        rating: rating,
        jobsDone: jobsDone,
        minPrice: minPrice ?? this.minPrice,
        maxPrice: maxPrice ?? this.maxPrice,
        areas: areas ?? this.areas,
        available: available ?? this.available,
        bio: bio,
        work: work,
      );
}

/// What the customer fills in on `/handyman/request/:id`.
class HandymanRequestDraft {
  const HandymanRequestDraft({
    required this.handymanId,
    required this.description,
    required this.address,
    required this.whenLabel,
    this.budget,
  });

  final String handymanId;

  /// The problem in the customer's words.
  final String description;

  /// Where the job is.
  final String address;

  /// The window the customer picked, already localised ("النهارده").
  final String whenLabel;

  /// What the customer expects to pay, or null when they left it open.
  final double? budget;
}

/// One job request as the handyman receives it.
class HandymanJobRequest {
  const HandymanJobRequest({
    required this.id,
    required this.handymanId,
    required this.handymanName,
    required this.description,
    required this.address,
    required this.whenLabel,
    required this.createdAt,
    this.budget,
    this.accepted,
  });

  final String id;
  final String handymanId;
  final String handymanName;
  final String description;
  final String address;
  final String whenLabel;
  final DateTime createdAt;
  final double? budget;

  /// null while it waits for an answer, then true or false.
  final bool? accepted;

  bool get pending => accepted == null;

  HandymanJobRequest copyWith({bool? accepted}) => HandymanJobRequest(
        id: id,
        handymanId: handymanId,
        handymanName: handymanName,
        description: description,
        address: address,
        whenLabel: whenLabel,
        createdAt: createdAt,
        budget: budget,
        accepted: accepted ?? this.accepted,
      );
}
