import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../rider_orders/domain/entities/ride_request.dart';
import 'providers/captain_providers.dart';
import 'widgets/captain_widgets.dart';

class ScheduledRequestsScreen extends ConsumerWidget {
  const ScheduledRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<RideRequest>> scheduled = ref.watch(scheduledRequestsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('طلباتي المجدولة')),
      body: scheduled.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: SkeletonList(itemCount: 3, height: 150),
        ),
        error: (Object error, StackTrace stack) => StateViews.error(
          error: error,
          onRetry: () => ref.invalidate(scheduledRequestsProvider),
        ),
        data: (List<RideRequest> list) {
          if (list.isEmpty) {
            return StateViews.empty(
              title: 'لا توجد طلبات مجدولة',
              message: 'الطلبات ذات المواعيد المستقبلية تظهر هنا في نافذة زمنية محددة.',
              icon: Icons.calendar_month_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(scheduledRequestsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.s32),
              itemCount: list.length,
              separatorBuilder: (_, __) => AppSpacing.h12,
              itemBuilder: (BuildContext context, int index) => CaptainRequestCard(
                request: list[index],
                onTap: () => context.push(AppRoutes.captainRequest(list[index].id)),
                onAccept: () => context.push(AppRoutes.captainRequest(list[index].id)),
              ),
            ),
          );
        },
      ),
    );
  }
}
