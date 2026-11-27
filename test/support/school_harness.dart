import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tawsellni/core/demo/demo_store.dart';
import 'package:tawsellni/core/theme/app_theme.dart';
import 'package:tawsellni/features/school/data/school_repository.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';
import 'package:tawsellni/features/school/domain/entities/student_models.dart';
import 'package:tawsellni/features/school/presentation/providers/school_providers.dart';

/// Seeded Step 9 fixtures from `DemoStore`.
const String youssefId = 'stu-youssef';
const String saraId = 'stu-sara';
const String malakId = 'stu-malak';
const String omarId = 'stu-omar';
const String youssefLineId = 'line-youssef';
const String malakLineId = 'line-malak';

SchoolSubscription demoLine(String id) => DemoStore.instance.schoolLineById(id)!;

/// Repository bound to the demo store as the seeded rider.
SchoolRepository demoSchoolRepository() =>
    SchoolRepository(client: null, demo: true, userId: DemoStore.riderId);

/// Repository bound to the seeded captain (the run screen).
SchoolRepository demoCaptainRepository() =>
    SchoolRepository(client: null, demo: true, userId: DemoStore.captainId);

/// Repository whose selected calls fail, to exercise error states.
class FailingSchoolRepository extends SchoolRepository {
  FailingSchoolRepository({
    this.failStudents = false,
    this.failStudent = false,
    this.failTrips = false,
    this.failInvoices = false,
    this.failRun = false,
    this.failMessages = false,
    bool captain = false,
  }) : super(
          client: null,
          demo: true,
          userId: captain ? DemoStore.captainId : DemoStore.riderId,
        );

  final bool failStudents;
  final bool failStudent;
  final bool failTrips;
  final bool failInvoices;
  final bool failRun;
  final bool failMessages;

  @override
  Future<List<Student>> students() => failStudents
      ? Future<List<Student>>.error(const AppFailure('تعذّر تحميل بيانات الأبناء.'))
      : super.students();

  @override
  Future<Student?> studentById(String id) => failStudent
      ? Future<Student?>.error(const AppFailure('تعذّر تحميل بيانات الطالب.'))
      : super.studentById(id);

  @override
  Future<StudentTrip?> studentTrip(String id) => failTrips
      ? Future<StudentTrip?>.error(const AppFailure('تعذّر تحميل حالة الطالب.'))
      : super.studentTrip(id);

  @override
  Future<List<SchoolInvoice>> invoices() => failInvoices
      ? Future<List<SchoolInvoice>>.error(const AppFailure('تعذّر تحميل الفواتير.'))
      : super.invoices();

  @override
  Future<SchoolRun> captainRun(String lineId) => failRun
      ? Future<SchoolRun>.error(const AppFailure('تعذّر تحميل رحلة المدرسة.'))
      : super.captainRun(lineId);

  @override
  Future<List<ParentMessage>> messages(String lineId) => failMessages
      ? Future<List<ParentMessage>>.error(const AppFailure('تعذّر تحميل الرسائل.'))
      : super.messages(lineId);
}

/// Minimal error type: the screens only render `toString()`.
class AppFailure implements Exception {
  const AppFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A guardian with no children yet.
class EmptySchoolRepository extends SchoolRepository {
  EmptySchoolRepository() : super(client: null, demo: true, userId: DemoStore.riderId);

  @override
  Future<List<Student>> students() async => const <Student>[];

  @override
  Future<StudentTrip?> studentTrip(String id) async => null;

  @override
  Future<List<SchoolInvoice>> invoices() async => const <SchoolInvoice>[];

  @override
  Future<List<AbsenceReport>> absences() async => const <AbsenceReport>[];
}

/// Records what the screens hand to the repository.
class RecordingSchoolRepository extends SchoolRepository {
  RecordingSchoolRepository() : super(client: null, demo: true, userId: DemoStore.riderId);

  final List<StudentDraft> studentDrafts = <StudentDraft>[];
  final List<AbsenceDraft> absenceDrafts = <AbsenceDraft>[];
  final List<String> sentMessages = <String>[];
  final List<({String studentId, SchoolAttendanceStatus status})> marks =
      <({String studentId, SchoolAttendanceStatus status})>[];

  @override
  Future<Student> addStudent(StudentDraft draft) {
    studentDrafts.add(draft);
    return super.addStudent(draft);
  }

  @override
  Future<AbsenceReport> reportAbsence(AbsenceDraft draft) {
    absenceDrafts.add(draft);
    return super.reportAbsence(draft);
  }

  @override
  Future<void> sendMessage(String lineId, String body) {
    sentMessages.add(body);
    return super.sendMessage(lineId, body);
  }
}

/// Captain repository that records attendance marks.
class RecordingCaptainRepository extends SchoolRepository {
  RecordingCaptainRepository()
      : super(client: null, demo: true, userId: DemoStore.captainId);

  final List<({String studentId, SchoolAttendanceStatus status})> marks =
      <({String studentId, SchoolAttendanceStatus status})>[];

  @override
  Future<SchoolRun> markAttendance({
    required String lineId,
    required String studentId,
    required SchoolAttendanceStatus status,
  }) {
    marks.add((studentId: studentId, status: status));
    return super.markAttendance(lineId: lineId, studentId: studentId, status: status);
  }
}

/// Container with the guardian repository (and the captain one when [captain]
/// is given), so no screen reaches AppConfig or Supabase.
ProviderContainer schoolContainer({
  SchoolRepository? repository,
  SchoolRepository? captainRepository,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      schoolRepositoryForProvider(false)
          .overrideWithValue(repository ?? demoSchoolRepository()),
      if (captainRepository != null)
        schoolRepositoryForProvider(true).overrideWithValue(captainRepository),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Tall surface so lists and sticky CTAs are laid out, as in the grocery tests.
void useTallScreen(WidgetTester tester, {double height = 1800}) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Router-backed app with a marker for every Step 9 destination.
Widget schoolRouterApp(Widget child, ProviderContainer container) {
  final GoRouter router = GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(path: '/', builder: (_, __) => child),
      GoRoute(
        path: '/school',
        builder: (_, __) => const Scaffold(body: Text('school-marker')),
      ),
      GoRoute(
        path: '/school/add-student',
        builder: (_, __) => const Scaffold(body: Text('add-student-marker')),
      ),
      GoRoute(
        path: '/school/tracking/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('tracking-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/school/invoices',
        builder: (_, __) => const Scaffold(body: Text('invoices-marker')),
      ),
      GoRoute(
        path: '/parent/absence/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('absence-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/parent/dashboard',
        builder: (_, __) => const Scaffold(body: Text('dashboard-marker')),
      ),
      GoRoute(
        path: '/parent/chat/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('chat-marker-${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/school/booking',
        builder: (_, __) => const Scaffold(body: Text('booking-marker')),
      ),
      GoRoute(
        path: '/captain/school',
        builder: (_, __) => const Scaffold(body: Text('captain-school-marker')),
      ),
      GoRoute(
        path: '/captain/school-trip/:id',
        builder: (_, GoRouterState state) =>
            Scaffold(body: Text('run-marker-${state.pathParameters['id']}')),
      ),
    ],
  );
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.light(),
      routerConfig: router,
      builder: (BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}
