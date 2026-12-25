import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/app_providers.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../domain/document_matrix.dart';

/// The document matrix for the signed-in account, in one place.
///
/// It lived inside the documents screen as a private provider, so the
/// registration form read the same papers through a **second** source
/// (`documentsSummaryProvider`) and could tell a man his approved ID card was
/// still «مطلوبة». Two sources for one fact is the defect; this is the one.
final FutureProvider<List<MatrixPaper>> documentMatrixProvider =
    FutureProvider<List<MatrixPaper>>((Ref ref) async {
  final AppUser? user = ref.watch(currentUserProvider);
  final List<UserRole> held = <UserRole>{
    if (user != null) ...user.roles,
    if (user != null) user.role,
  }.toList();
  return ref.read(documentsRepositoryProvider).documentMatrix(held);
});
