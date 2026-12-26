import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_text_styles.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_widgets.dart';
import '../domain/entities/news_models.dart';

/// آخر الأخبار: منشورات الإدارة والإعلانات، مع إعجاب وتعليقات من العملاء والكباتن.
class NewsScreen extends ConsumerWidget {
  const NewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<NewsPost>> feed = ref.watch(newsFeedProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('آخر الأخبار'),
        actions: <Widget>[
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => ref.invalidate(newsFeedProvider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(newsFeedProvider);
          await ref.read(newsFeedProvider.future);
        },
        child: feed.when(
          loading: () => const SkeletonList(itemCount: 3, height: 180),
          error: (Object error, StackTrace stack) => StateViews.error(
            error: error,
            onRetry: () => ref.invalidate(newsFeedProvider),
          ),
          data: (List<NewsPost> posts) {
            if (posts.isEmpty) {
              return const EmptyView(
                title: 'لا توجد أخبار بعد',
                message: 'ستظهر هنا إعلانات الإدارة والعروض الجديدة.',
                icon: Icons.campaign_outlined,
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 96),
              itemCount: posts.length,
              separatorBuilder: (_, __) => AppSpacing.h12,
              itemBuilder: (BuildContext context, int index) =>
                  _PostCard(post: posts[index]),
            );
          },
        ),
      ),
    );
  }
}

class _PostCard extends ConsumerWidget {
  const _PostCard({required this.post});

  final NewsPost post;

  Future<void> _toggleLike(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(newsRepositoryProvider).toggleLike(post);
      ref.invalidate(newsFeedProvider);
    } catch (error) {
      if (context.mounted) showAppSnack(context, AppErrors.message(error), error: true);
    }
  }

  void _openComments(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CommentsSheet(post: post),
    ).then((_) {
      // Engagement counters changed while the sheet was open.
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ThemeData theme = Theme.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0),
            child: Row(
              children: <Widget>[
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(
                    post.authorRole == 'admin' ? Icons.campaign_rounded : Icons.person_rounded,
                    size: 18,
                    color: AppColors.primaryDark,
                  ),
                ),
                AppSpacing.w8,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(post.authorName, style: theme.textTheme.titleSmall),
                          ),
                          AppSpacing.w8,
                          Text(post.authorLabel, style: theme.textTheme.labelSmall),
                        ],
                      ),
                      Text(Dates.full(post.createdAt), style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
                if (post.pinned)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8, vertical: AppSpacing.s4),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.14),
                      borderRadius: AppRadius.pillAll,
                    ),
                    child: Text(
                      'مثبّت',
                      style: TextStyle(fontFamily: AppTextStyles.fontFamily, fontSize: 12, color: AppColors.warning),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, 0),
            child: Text(post.title, style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.s4, AppSpacing.md, AppSpacing.sm),
            child: Text(post.body, style: theme.textTheme.bodySmall),
          ),
          if (post.imageUrl != null && post.imageUrl!.isNotEmpty)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.network(
                post.imageUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: AppColors.primarySoft,
                  alignment: Alignment.center,
                  child: Icon(Icons.image_not_supported_outlined, color: AppColors.primaryDark),
                ),
              ),
            ),
          const Divider(height: 1),
          Row(
            children: <Widget>[
              TextButton.icon(
                onPressed: () => _toggleLike(context, ref),
                icon: Icon(
                  post.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  size: 18,
                  color: post.likedByMe ? AppColors.danger : theme.colorScheme.onSurfaceVariant,
                ),
                label: Text('${post.likes}'),
              ),
              TextButton.icon(
                onPressed: () => _openComments(context),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                label: Text('${post.commentsCount} تعليق'),
              ),
              const Spacer(),
              Icon(Icons.people_alt_outlined, size: 17, color: theme.colorScheme.outline),
              AppSpacing.w8,
            ],
          ),
        ],
      ),
    );
  }
}

class _CommentsSheet extends ConsumerStatefulWidget {
  const _CommentsSheet({required this.post});

  final NewsPost post;

  @override
  ConsumerState<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends ConsumerState<_CommentsSheet> {
  final TextEditingController _controller = TextEditingController();
  List<NewsComment> _comments = <NewsComment>[];
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final List<NewsComment> comments =
          await ref.read(newsRepositoryProvider).comments(widget.post.id);
      if (mounted) {
        setState(() {
          _comments = comments;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final String body = _controller.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final NewsComment comment =
          await ref.read(newsRepositoryProvider).addComment(widget.post.id, body);
      if (!mounted) return;
      setState(() {
        _comments = <NewsComment>[..._comments, comment];
        _controller.clear();
      });
      ref.invalidate(newsFeedProvider);
    } catch (error) {
      if (mounted) showAppSnack(context, AppErrors.message(error), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: <Widget>[
            AppSpacing.h8,
            Container(width: 40, height: 4, decoration: BoxDecoration(color: theme.dividerColor, borderRadius: AppRadius.pillAll)),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: <Widget>[
                  const Icon(Icons.chat_bubble_outline_rounded, size: 20),
                  AppSpacing.w8,
                  Expanded(child: Text('التعليقات', style: theme.textTheme.titleMedium)),
                  Text('${_comments.length}', style: theme.textTheme.labelSmall),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _comments.isEmpty
                      ? const EmptyView(
                          title: 'لا توجد تعليقات',
                          message: 'كن أول من يعلّق على المنشور.',
                          icon: Icons.forum_outlined,
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          itemCount: _comments.length,
                          separatorBuilder: (_, __) => const Divider(height: 20),
                          itemBuilder: (BuildContext context, int index) {
                            final NewsComment comment = _comments[index];
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: AppColors.primarySoft,
                                  child: Text(
                                    comment.authorName.characters.first,
                                    style: TextStyle(fontSize: 12, color: AppColors.primaryDark),
                                  ),
                                ),
                                AppSpacing.w8,
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Flexible(
                                            child: Text(
                                              comment.authorName,
                                              style: theme.textTheme.titleSmall,
                                            ),
                                          ),
                                          AppSpacing.w8,
                                          Text(comment.authorLabel, style: theme.textTheme.labelSmall),
                                          const Spacer(),
                                          Text(
                                            Dates.dayShort(comment.createdAt),
                                            style: theme.textTheme.labelSmall,
                                          ),
                                        ],
                                      ),
                                      Text(comment.body, style: theme.textTheme.bodySmall),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'اكتب تعليقك…',
                        prefixIcon: Icon(Icons.edit_outlined),
                      ),
                    ),
                  ),
                  AppSpacing.w8,
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
