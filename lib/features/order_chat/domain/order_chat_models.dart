/// The conversation between the parties on one order.
///
/// The rules live in the database (`20270178_order_chat.sql`): a thread is the
/// unordered pair of two people on one order, a participant reads only the
/// pairs they are in, the sender's role is checked against the order rather
/// than trusted from the app, and nothing is ever deleted. This file is the
/// shape those rows travel in, and nothing here re-implements a rule.
library;

/// Which kind of order a conversation hangs off.
///
/// The same five the database's `order_messages.order_kind` check accepts, in
/// the same words, so a value can never be translated into a different one on
/// the way out.
enum OrderChatKind {
  ride('ride'),
  kitchen('kitchen'),
  shipment('shipment'),
  grocery('grocery'),
  school('school');

  const OrderChatKind(this.db);

  /// The value the database stores.
  final String db;

  static OrderChatKind? fromDb(String? value) {
    for (final OrderChatKind kind in OrderChatKind.values) {
      if (kind.db == value) return kind;
    }
    return null;
  }
}

/// What someone is on one order.
///
/// `support` is the admin's voice: it renders as «الدعم» and is never one of
/// the parties, so nobody can put words in a party's mouth.
enum OrderChatRole {
  customer('customer'),
  cook('cook'),
  courier('courier'),
  support('support');

  const OrderChatRole(this.db);

  final String db;

  static OrderChatRole? fromDb(String? value) {
    for (final OrderChatRole role in OrderChatRole.values) {
      if (role.db == value) return role;
    }
    return null;
  }
}

/// One person on the order, as the server describes them.
///
/// There is deliberately no phone number here. The server function that builds
/// these returns an id, a role and a name, because addressing a message needs
/// the id and nothing else.
class OrderChatParty {
  const OrderChatParty({
    required this.userId,
    required this.role,
    required this.name,
  });

  final String userId;
  final OrderChatRole role;
  final String name;

  factory OrderChatParty.fromJson(Map<String, dynamic> json) => OrderChatParty(
        userId: '${json['user_id']}',
        role: OrderChatRole.fromDb(json['role'] as String?) ?? OrderChatRole.customer,
        name: (json['name'] as String?)?.trim() ?? '',
      );

  /// What the thread header shows. The server already falls back to the role's
  /// Arabic noun, so an empty name here means the row had none at all.
  String get displayName => name.isEmpty ? _roleNoun : name;

  String get _roleNoun => switch (role) {
        OrderChatRole.cook => 'الطباخة',
        OrderChatRole.courier => 'المندوب',
        OrderChatRole.support => 'الدعم',
        OrderChatRole.customer => 'العميل',
      };
}

/// One message in one thread.
class OrderChatMessage {
  const OrderChatMessage({
    required this.id,
    required this.fromUser,
    required this.toUser,
    required this.role,
    required this.body,
    required this.createdAt,
    this.kind = 'text',
    this.mediaPath,
    this.durationSeconds,
    this.readAt,
  });

  final String id;

  /// Null when the account that sent it was deleted: the record of what was
  /// said outlives the account, which is why the column is nullable.
  final String? fromUser;
  final String toUser;
  final OrderChatRole role;
  final String body;
  final DateTime createdAt;

  /// `text` or `voice`. Voice rows can only be written by a recorder that does
  /// not exist in the app yet (`20270179_voice_notes.sql` says so itself); a
  /// voice row is rendered as a label rather than dropped, so one that arrives
  /// from the panel is never invisible.
  final String kind;
  final String? mediaPath;
  final int? durationSeconds;
  final DateTime? readAt;

  bool isMine(String? myUserId) => fromUser != null && fromUser == myUserId;

  bool get isVoice => kind == 'voice';

  factory OrderChatMessage.fromMap(Map<String, dynamic> row) => OrderChatMessage(
        id: '${row['id']}',
        fromUser: row['from_user'] as String?,
        toUser: '${row['to_user']}',
        role: OrderChatRole.fromDb(row['sender_role'] as String?) ?? OrderChatRole.support,
        body: (row['body'] as String?) ?? '',
        createdAt: DateTime.tryParse('${row['created_at']}')?.toLocal() ?? DateTime.now(),
        kind: (row['kind'] as String?) ?? 'text',
        mediaPath: row['media_path'] as String?,
        durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
        readAt: DateTime.tryParse('${row['read_at']}')?.toLocal(),
      );
}

/// One counterpart and everything said with them on this order.
class OrderChatThread {
  const OrderChatThread({
    required this.party,
    required this.messages,
  });

  final OrderChatParty party;
  final List<OrderChatMessage> messages;

  OrderChatMessage? get last => messages.isEmpty ? null : messages.last;

  /// Whether this thread has somebody to answer. The support thread has no
  /// counterpart id to address, so it is read-only from the app: support is
  /// reached through the support screen, which is where the admin expects it.
  bool get canReply => party.userId.isNotEmpty && party.role != OrderChatRole.support;

  int unreadFor(String? myUserId) => messages
      .where((OrderChatMessage m) => m.toUser == myUserId && m.readAt == null)
      .length;
}
