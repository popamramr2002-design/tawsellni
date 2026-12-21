import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/config/environment.dart';
import '../../../../core/demo/demo_store.dart';
import '../../../../core/network/supabase_providers.dart';
import '../../../auth/presentation/providers/auth_controller.dart';
import '../../data/school_repository.dart';
import '../../domain/entities/school_models.dart';
import '../../domain/entities/student_models.dart';

/// School transport repositories. The captain side reads the seeded captain
/// account in demo mode, exactly like the wallet does.
final ProviderFamily<SchoolRepository, bool> schoolRepositoryForProvider =
    Provider.family<SchoolRepository, bool>((ref, bool captain) {
  final String? userId = ref.watch(currentUserProvider)?.id;
  final bool demo = !EnvironmentConfig.useBackend ||
      AppConfig.demoMode ||
      ref.watch(supabaseClientProvider) == null ||
      userId == null;
  if (captain && demo) {
    return SchoolRepository(
      client: ref.watch(supabaseClientProvider),
      demo: true,
      userId: DemoStore.captainId,
    );
  }
  return SchoolRepository(
    client: ref.watch(supabaseClientProvider),
    demo: demo,
    userId: userId,
  );
});

final FutureProvider<List<School>> schoolsProvider = FutureProvider<List<School>>(
  (ref) => ref.watch(schoolRepositoryForProvider(false)).schools(),
);

final FutureProvider<List<SchoolSubscription>> mySchoolSubscriptionsProvider =
    FutureProvider<List<SchoolSubscription>>(
  (ref) => ref.watch(schoolRepositoryForProvider(false)).mySubscriptions(),
);

final FutureProvider<List<SchoolSubscription>> availableSchoolLinesProvider =
    FutureProvider<List<SchoolSubscription>>(
  (ref) => ref.watch(schoolRepositoryForProvider(true)).availableLines(),
);

final FutureProvider<List<SchoolSubscription>> captainSchoolRunsProvider =
    FutureProvider<List<SchoolSubscription>>(
  (ref) => ref.watch(schoolRepositoryForProvider(true)).captainRuns(),
);

// ---------- children ----------

final FutureProvider<List<Student>> studentsProvider = FutureProvider<List<Student>>(
  (ref) => ref.watch(schoolRepositoryForProvider(false)).students(),
);

final FutureProviderFamily<Student?, String> studentByIdProvider =
    FutureProvider.family<Student?, String>(
  (ref, String id) => ref.watch(schoolRepositoryForProvider(false)).studentById(id),
);

/// Today's phase of one child (attendance + line schedule).
final FutureProviderFamily<StudentTrip?, String> studentTripProvider =
    FutureProvider.family<StudentTrip?, String>(
  (ref, String id) => ref.watch(schoolRepositoryForProvider(false)).studentTrip(id),
);

/// Every child with today's phase, for the home and dashboard cards. One
/// repository call per child: a guardian has a handful of them, and it keeps
/// the demo and Supabase paths identical.
final FutureProvider<List<StudentTrip>> studentTripsProvider =
    FutureProvider<List<StudentTrip>>((ref) async {
  final SchoolRepository repository = ref.watch(schoolRepositoryForProvider(false));
  final List<Student> students = await ref.watch(studentsProvider.future);
  final List<StudentTrip> trips = <StudentTrip>[];
  for (final Student student in students) {
    final StudentTrip? trip = await repository.studentTrip(student.id);
    if (trip != null) trips.add(trip);
  }
  return trips;
});

/// Everything `/school/add-student` collects; the controller owns the submit
/// state so the screen stays free of repository calls.
class AddStudentState {
  const AddStudentState({this.submitting = false, this.error});

  final bool submitting;
  final String? error;
}

final NotifierProvider<AddStudentController, AddStudentState> addStudentProvider =
    NotifierProvider<AddStudentController, AddStudentState>(AddStudentController.new);

class AddStudentController extends Notifier<AddStudentState> {
  @override
  AddStudentState build() => const AddStudentState();

  /// Returns the saved student, or null when validation/saving failed (the
  /// reason is in [AddStudentState.error]).
  Future<Student?> submit(StudentDraft draft) async {
    if (state.submitting) return null;
    final String? problem = draft.validate(DateTime.now());
    if (problem != null) {
      state = AddStudentState(error: problem);
      return null;
    }
    state = const AddStudentState(submitting: true);
    try {
      final SchoolRepository repository = ref.read(schoolRepositoryForProvider(false));
      StudentDraft effective = draft;
      if (draft.lineId == null || draft.lineId!.isEmpty) {
        final user = ref.read(currentUserProvider);
        final SchoolSubscription seat = await repository.requestSeat(
          draft,
          guardianName: user?.name ?? 'ولي الأمر',
          guardianPhone: user?.phone ?? '',
        );
        effective = draft.copyWith(lineId: seat.id);
      }
      final Student student = await repository.addStudent(effective);
      ref.invalidate(studentsProvider);
      ref.invalidate(mySchoolSubscriptionsProvider);
      ref.invalidate(availableSchoolLinesProvider);
      state = const AddStudentState();
      return student;
    } catch (error) {
      state = AddStudentState(error: '$error');
      return null;
    }
  }
}

// ---------- bills ----------

final FutureProvider<List<SchoolInvoice>> schoolInvoicesProvider =
    FutureProvider<List<SchoolInvoice>>(
  (ref) => ref.watch(schoolRepositoryForProvider(false)).invoices(),
);

class InvoicePaymentState {
  const InvoicePaymentState({this.payingId, this.error});

  final String? payingId;
  final String? error;

  bool isPaying(String id) => payingId == id;
}

final NotifierProvider<InvoicePaymentController, InvoicePaymentState>
    invoicePaymentProvider =
    NotifierProvider<InvoicePaymentController, InvoicePaymentState>(
        InvoicePaymentController.new);

class InvoicePaymentController extends Notifier<InvoicePaymentState> {
  @override
  InvoicePaymentState build() => const InvoicePaymentState();

  Future<bool> pay(SchoolInvoice invoice, String method) async {
    if (state.payingId != null) return false;
    state = InvoicePaymentState(payingId: invoice.id);
    try {
      await ref
          .read(schoolRepositoryForProvider(false))
          .payInvoice(invoice.id, method: method);
      ref.invalidate(schoolInvoicesProvider);
      state = const InvoicePaymentState();
      return true;
    } catch (error) {
      state = InvoicePaymentState(error: '$error');
      return false;
    }
  }
}

// ---------- absence ----------

final FutureProvider<List<AbsenceReport>> schoolAbsencesProvider =
    FutureProvider<List<AbsenceReport>>(
  (ref) => ref.watch(schoolRepositoryForProvider(false)).absences(),
);

class AbsenceState {
  const AbsenceState({this.submitting = false, this.error});

  final bool submitting;
  final String? error;
}

final NotifierProvider<AbsenceController, AbsenceState> absenceProvider =
    NotifierProvider<AbsenceController, AbsenceState>(AbsenceController.new);

class AbsenceController extends Notifier<AbsenceState> {
  @override
  AbsenceState build() => const AbsenceState();

  Future<AbsenceReport?> submit(AbsenceDraft draft) async {
    if (state.submitting) return null;
    final String? problem = draft.validate(DateTime.now());
    if (problem != null) {
      state = AbsenceState(error: problem);
      return null;
    }
    state = const AbsenceState(submitting: true);
    try {
      final AbsenceReport report =
          await ref.read(schoolRepositoryForProvider(false)).reportAbsence(draft);
      ref.invalidate(schoolAbsencesProvider);
      ref.invalidate(studentTripProvider(draft.studentId));
      state = const AbsenceState();
      return report;
    } catch (error) {
      state = AbsenceState(error: '$error');
      return null;
    }
  }
}

// ---------- captain run ----------

/// The captain's live run list for one line. Marking a child reloads the run
/// from the repository, so the progress bar and the counts cannot disagree.
final AsyncNotifierProviderFamily<SchoolRunController, SchoolRun, String>
    captainSchoolRunProvider =
    AsyncNotifierProvider.family<SchoolRunController, SchoolRun, String>(
        SchoolRunController.new);

class SchoolRunController extends FamilyAsyncNotifier<SchoolRun, String> {
  @override
  Future<SchoolRun> build(String lineId) =>
      ref.watch(schoolRepositoryForProvider(true)).captainRun(lineId);

  Future<String?> mark(String studentId, SchoolAttendanceStatus status) async {
    final SchoolRun? current = state.value;
    if (current == null) return null;
    try {
      state = AsyncData<SchoolRun>(
        await ref.read(schoolRepositoryForProvider(true)).markAttendance(
              lineId: arg,
              studentId: studentId,
              status: status,
            ),
      );
      return null;
    } catch (error) {
      // Keep the last known run on screen; the screen shows the message.
      state = AsyncData<SchoolRun>(current);
      return '$error';
    }
  }
}

// ---------- chat ----------

final FutureProviderFamily<List<ParentMessage>, String> parentMessagesProvider =
    FutureProvider.family<List<ParentMessage>, String>(
  (ref, String lineId) =>
      ref.watch(schoolRepositoryForProvider(false)).messages(lineId),
);
