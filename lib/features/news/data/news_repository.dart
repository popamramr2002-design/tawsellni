import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/news_models.dart';

/// News feed shared by riders and captains: posts, likes and comments.
class NewsRepository {
  NewsRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
    required String? userName,
    required bool captain,
  })  : _client = client,
        _demo = demo,
        _userId = userId ?? '',
        _userName = userName ?? 'مستخدم',
        _captain = captain;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String _userId;
  final String _userName;
  final bool _captain;

  /// Explicit column list (DEBT-042) — shared const per table.
  static const String _postCommentColumns =
      'id, post_id, author_name, author_role, body, created_at';
  Future<List<NewsPost>> feed() async {
    if (_demo) return DemoStore.instance.newsFeedFor(_userId);
    try {
      final List<dynamic> rows = await _client!.rpc(
        'news_feed',
        params: <String, dynamic>{'p_user': _userId},
      ) as List<dynamic>;
      return rows.map((dynamic row) => NewsPost.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل آخر الأخبار.');
    }
  }

  Future<void> toggleLike(NewsPost post) async {
    if (_demo) {
      DemoStore.instance.toggleNewsLike(post.id, _userId);
      return;
    }
    try {
      await _client!.rpc(
        'toggle_post_like',
        params: <String, dynamic>{'p_post': post.id},
      );
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تسجيل الإعجاب.');
    }
  }

  Future<List<NewsComment>> comments(String postId) async {
    if (_demo) {
      return List<NewsComment>.of(DemoStore.instance.newsComments[postId] ?? <NewsComment>[]);
    }
    try {
      final List<dynamic> rows = await _client!
          .from('post_comments')
          .select(_postCommentColumns)
          .eq('post_id', postId)
          .order('created_at');
      return rows.map((dynamic row) => NewsComment.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل التعليقات.');
    }
  }

  Future<NewsComment> addComment(String postId, String body) async {
    if (_demo) {
      return DemoStore.instance.addNewsComment(
        postId: postId,
        userId: _userId,
        authorName: _userName,
        authorRole: _captain ? 'captain' : 'rider',
        body: body,
      );
    }
    try {
      final Map<String, dynamic> row = await _client!
          .from('post_comments')
          .insert(<String, dynamic>{
            'post_id': postId,
            'author_id': _userId,
            'body': body,
          })
          .select(_postCommentColumns)
          .single();
      return NewsComment(
        id: Json.str(row['id']),
        postId: postId,
        authorName: _userName,
        authorRole: _captain ? 'captain' : 'rider',
        body: body,
        createdAt: Json.date(row['created_at']),
      );
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إضافة التعليق.');
    }
  }
}
