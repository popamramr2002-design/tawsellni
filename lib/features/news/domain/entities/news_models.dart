import '../../../../core/utils/json_utils.dart';

/// A post published by the platform (news, offers, announcements).
class NewsPost {
  const NewsPost({
    required this.id,
    required this.title,
    required this.body,
    required this.authorName,
    required this.createdAt,
    this.authorRole = 'admin',
    this.imageUrl,
    this.pinned = false,
    this.likes = 0,
    this.commentsCount = 0,
    this.likedByMe = false,
  });

  final String id;
  final String title;
  final String body;
  final String authorName;
  final String authorRole;
  final DateTime createdAt;
  final String? imageUrl;
  final bool pinned;
  final int likes;
  final int commentsCount;
  final bool likedByMe;

  String get authorLabel => switch (authorRole) {
        'captain' => 'كابتن',
        'rider' => 'عميل',
        _ => 'إدارة توصّلني',
      };

  NewsPost copyWith({bool? likedByMe, int? likes, int? commentsCount}) => NewsPost(
        id: id,
        title: title,
        body: body,
        authorName: authorName,
        authorRole: authorRole,
        createdAt: createdAt,
        imageUrl: imageUrl,
        pinned: pinned,
        likes: likes ?? this.likes,
        commentsCount: commentsCount ?? this.commentsCount,
        likedByMe: likedByMe ?? this.likedByMe,
      );

  factory NewsPost.fromMap(Map<String, dynamic> map) => NewsPost(
        id: Json.str(map['id']),
        title: Json.str(map['title']),
        body: Json.str(map['body']),
        authorName: Json.str(map['author_name'], 'توصّلني'),
        authorRole: Json.str(map['author_role'], 'admin'),
        createdAt: Json.date(map['created_at']),
        imageUrl: Json.strOrNull(map['image_url']),
        pinned: Json.boolean(map['pinned']),
        likes: Json.integer(map['likes']),
        commentsCount: Json.integer(map['comments_count']),
        likedByMe: Json.boolean(map['liked']),
      );
}

class NewsComment {
  const NewsComment({
    required this.id,
    required this.postId,
    required this.authorName,
    required this.body,
    required this.createdAt,
    this.authorRole = 'rider',
  });

  final String id;
  final String postId;
  final String authorName;
  final String authorRole;
  final String body;
  final DateTime createdAt;

  String get authorLabel => switch (authorRole) {
        'captain' => 'كابتن',
        'admin' => 'إدارة',
        _ => 'عميل',
      };

  factory NewsComment.fromMap(Map<String, dynamic> map) => NewsComment(
        id: Json.str(map['id']),
        postId: Json.str(map['post_id']),
        authorName: Json.str(map['author_name'], 'مستخدم'),
        authorRole: Json.str(map['author_role'], 'rider'),
        body: Json.str(map['body']),
        createdAt: Json.date(map['created_at']),
      );
}
