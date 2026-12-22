import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/school_models.dart';
import '../domain/entities/student_models.dart';

/// School transport: the catalogue of served schools and the monthly seat
/// subscriptions that a captain claims and runs.
class SchoolRepository {
  SchoolRepository({
    required sb.SupabaseClient? client,
    required bool demo,
    required String? userId,
  })  : _client = client,
        _demo = demo,
        _userId = userId;

  final sb.SupabaseClient? _client;
  final bool _demo;
  final String? _userId;

  /// Explicit column lists (DEBT-042) — shared const per table.
  static const String _schoolColumns =
      'id, name, area, address, lat, lng, stages, active, monthly_price, quarterly_price, '
      'annual_price, sibling_discount_second, sibling_discount_third, registration_fee';
  static const String _subscriptionColumns =
      'id, guardian_id, guardian_name, guardian_phone, child_name, child_grade, school_id, '
      'school_name, school_area, pickup_address, pickup_lat, pickup_lng, distance_km, vehicle, '
      'days, morning_time, return_time, round_trip, monthly_price, starts_on, created_at, '
      'status, captain_id, captain_name, captain_phone, matron_name, matron_phone, notes, '
      'payment_method';
  static const String _studentColumns =
      'id, guardian_id, school_id, route_id, name, grade, birth_date, gender, photo_url, notes, '
      'active, blood_type, medical_notes, pickup_address, pickup_lat, pickup_lng, '
      'entrance_photo_url, emergency_contacts, line_id, created_at, updated_at';
  static const String _absenceColumns =
      'id, student_id, guardian_id, date, reason, notes, notify_school, notify_matron, created_at';
  static const String _attendanceColumns = 'student_id, status';
  static const String _attendanceStatusColumns = 'status';
  static const String _parentMessageColumns =
      'id, line_id, sender_id, sender_name, body, created_at';
  static const String _invoiceColumns =
      'id, student_id, guardian_id, school_id, period, amount, discount, total, status, '
      'due_date, paid_at, payment_method, note';

  String get _uid => _userId ?? '';

  Future<List<School>> schools() async {
    if (_demo) {
      return DemoStore.instance.schools.where((School s) => s.active).toList(growable: false);
    }
    try {
      final List<dynamic> rows =
          await _client!.from('schools').select(_schoolColumns).eq('active', true).order('name');
      return rows.map((dynamic row) => School.fromMap(Json.map(row))).toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل قائمة المدارس.');
    }
  }

  /// Subscriptions of the signed-in guardian.
  Future<List<SchoolSubscription>> mySubscriptions() async {
    if (_demo) return DemoStore.instance.subscriptionsForGuardian(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('school_subscriptions')
          .select(_subscriptionColumns)
          .eq('guardian_id', _uid)
          .order('created_at', ascending: false);
      return rows.map((dynamic row) => SchoolSubscription.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل اشتراكات المدارس.');
    }
  }

  Future<SchoolSubscription> subscribe(SchoolSubscription draft) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return DemoStore.instance.addSchoolSubscription(draft);
    }
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!.from('school_subscriptions').insert(draft.toInsert()).select(_subscriptionColumns).single(),
      );
      return SchoolSubscription.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال طلب الاشتراك.');
    }
  }

  /// Creates a pending seat request for a child registered by a guardian.
  /// The captain sees it in `availableLines()` and accepts it directly.
  Future<SchoolSubscription> requestSeat(
    StudentDraft draft, {
    required String guardianName,
    required String guardianPhone,
  }) async {
    final double distanceKm;
    if (_demo) {
      distanceKm = 0;
    } else {
      try {
        final Map<String, dynamic>? row = await _client!
            .from('schools')
            .select(_schoolColumns)
            .eq('id', draft.schoolId)
            .maybeSingle();
        if (row == null) throw const AppException('المدرسة غير موجودة.');
        final School school = School.fromMap(Json.map(row));
        distanceKm = schoolDistanceKm(
          fromLat: draft.pickupLat,
          fromLng: draft.pickupLng,
          toLat: school.lat,
          toLng: school.lng,
        );
      } catch (error) {
        if (error is AppException) rethrow;
        throw AppException.backend(error, message: 'تعذّر تجهيز طلب المقعد.');
      }
    }
    final SchoolQuote quote = SchoolPricing.quote(
      distanceKm: distanceKm,
      vehicle: SchoolVehicle.van,
      daysPerWeek: schoolWeekdays.length,
      roundTrip: true,
    );
    final SchoolSubscription request = SchoolSubscription(
      id: 'pending-${DateTime.now().microsecondsSinceEpoch}',
      guardianId: _uid,
      guardianName: guardianName,
      guardianPhone: guardianPhone,
      childName: draft.name.trim(),
      childGrade: draft.grade.trim(),
      schoolId: draft.schoolId,
      schoolName: draft.schoolName,
      schoolArea: '',
      pickupAddress: draft.pickupAddress,
      pickupLat: draft.pickupLat,
      pickupLng: draft.pickupLng,
      distanceKm: distanceKm,
      vehicle: SchoolVehicle.van,
      days: schoolWeekdays,
      morningTime: '06:45',
      returnTime: '14:30',
      roundTrip: true,
      monthlyPrice: quote.monthly,
      startsOn: DateTime.now().add(const Duration(days: 1)),
      createdAt: DateTime.now(),
      status: SchoolSubscriptionStatus.pending,
      notes: 'طلب مقعد تلقائي عند تسجيل الطالب',
    );
    if (_demo) {
      return DemoStore.instance.addSchoolSubscription(request);
    }
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!
            .from('school_subscriptions')
            .insert(request.toInsert())
            .select(_subscriptionColumns)
            .single(),
      );
      return SchoolSubscription.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال طلب المقعد للمدرسة.');
    }
  }

  /// Lines a captain can claim: waiting for a captain and still live.
  Future<List<SchoolSubscription>> availableLines() async {
    if (_demo) return DemoStore.instance.availableSchoolLines();
    try {
      final List<dynamic> rows = await _client!
          .from('school_subscriptions')
          .select(_subscriptionColumns)
          .isFilter('captain_id', null)
          .inFilter('status', <String>['pending', 'active'])
          .order('created_at', ascending: false);
      return rows.map((dynamic row) => SchoolSubscription.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل خطوط المدارس المتاحة.');
    }
  }

  /// Lines the captain already runs.
  Future<List<SchoolSubscription>> captainRuns() async {
    if (_demo) return DemoStore.instance.schoolRunsForCaptain(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('school_subscriptions')
          .select(_subscriptionColumns)
          .eq('captain_id', _uid)
          .inFilter('status', <String>['pending', 'active', 'paused'])
          .order('created_at', ascending: false);
      return rows.map((dynamic row) => SchoolSubscription.fromMap(Json.map(row))).toList();
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل خطوطك.');
    }
  }

  /// A captain claims a line. The database RPC checks the line is still free
  /// and stamps the captain on it, so two captains cannot take the same child.
  Future<void> acceptLine(SchoolSubscription line) async {
    if (_demo) {
      DemoStore.instance.acceptSchoolLine(line.id, captainId: _uid);
      return;
    }
    try {
      await _client!.rpc('accept_school_line', params: <String, dynamic>{'p_line': line.id});
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر استلام الخط. ربما استلمه كابتن آخر.');
    }
  }

  Future<void> setStatus(String id, SchoolSubscriptionStatus status) async {
    if (_demo) {
      DemoStore.instance.setSchoolStatus(id, status);
      return;
    }
    try {
      await _client!
          .from('school_subscriptions')
          .update(<String, dynamic>{'status': status.apiValue})
          .eq('id', id);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحديث حالة الاشتراك.');
    }
  }

  // ---------- children, bills, absence and the daily run ----------

  Future<List<Student>> students() async {
    if (_demo) return DemoStore.instance.studentsForGuardian(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('students')
          .select('$_studentColumns, schools(name)')
          .eq('guardian_id', _uid)
          .eq('active', true)
          .order('created_at', ascending: false);
      return rows.map((dynamic row) => Student.fromMap(Json.map(row))).toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل بيانات الأبناء.');
    }
  }

  Future<Student> addStudent(StudentDraft draft) async {
    final String? problem = draft.validate(DateTime.now());
    if (problem != null) throw AppException(problem);
    if (_demo) {
      final DateTime now = DateTime.now();
      return DemoStore.instance.addStudent(
        draft.toStudent('stu-${now.microsecondsSinceEpoch}', now),
      );
    }
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!
            .from('students')
            .insert(draft.toInsert())
            .select('$_studentColumns, schools(name)')
            .single(),
      );
      return Student.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ بيانات الطالب.');
    }
  }

  Future<Student?> studentById(String id) async {
    if (_demo) return DemoStore.instance.studentById(id);
    try {
      final Map<String, dynamic>? row = await _client!
          .from('students')
          .select('$_studentColumns, schools(name)')
          .eq('id', id)
          .maybeSingle();
      return row == null ? null : Student.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل بيانات الطالب.');
    }
  }

  /// Today's phase of one child: attendance + line schedule (no GPS feed yet).
  Future<StudentTrip?> studentTrip(String id) async {
    final DateTime now = DateTime.now();
    if (_demo) {
      final Student? student = DemoStore.instance.studentById(id);
      if (student == null) return null;
      final SchoolSubscription? line = student.hasLine
          ? DemoStore.instance.schoolLineById(student.lineId!)
          : null;
      return buildStudentTrip(
        student: student,
        line: line,
        attendance: DemoStore.instance.attendanceFor(id, now),
        now: now,
      );
    }
    try {
      final Student? student = await studentById(id);
      if (student == null) return null;
      SchoolSubscription? line;
      if (student.hasLine) {
        final Map<String, dynamic>? row = await _client!
            .from('school_subscriptions')
            .select(_subscriptionColumns)
            .eq('id', student.lineId!)
            .maybeSingle();
        if (row != null) line = SchoolSubscription.fromMap(row);
      }
      final String day = dateOnly(now).toIso8601String().split('T').first;
      final Map<String, dynamic>? attendanceRow = await _client!
          .from('school_attendance')
          .select(_attendanceStatusColumns)
          .eq('student_id', id)
          .eq('date', day)
          .maybeSingle();
      return buildStudentTrip(
        student: student,
        line: line,
        attendance: SchoolAttendanceStatusX.fromName(
          attendanceRow == null ? null : Json.strOrNull(attendanceRow['status']),
        ),
        now: now,
      );
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل حالة الطالب.');
    }
  }

  Future<List<SchoolInvoice>> invoices() async {
    if (_demo) return DemoStore.instance.invoicesForGuardian(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('school_invoices')
          .select('$_invoiceColumns, students(name)')
          .eq('guardian_id', _uid)
          .order('due_date', ascending: false);
      return rows
          .map((dynamic row) => SchoolInvoice.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل فواتير المدرسة.');
    }
  }

  Future<SchoolInvoice> payInvoice(String id, {required String method}) async {
    if (_demo) return DemoStore.instance.markInvoicePaid(id, method: method);
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!.rpc('pay_school_invoice', params: <String, dynamic>{
          'p_invoice': id,
          'p_method': method,
        }),
      );
      return SchoolInvoice.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر دفع الفاتورة. حاول مرة أخرى.');
    }
  }

  Future<AbsenceReport> reportAbsence(AbsenceDraft draft) async {
    final String? problem = draft.validate(DateTime.now());
    if (problem != null) throw AppException(problem);
    if (_demo) {
      return DemoStore.instance.addAbsenceReport(
        AbsenceReport(
          id: 'abs-${DateTime.now().microsecondsSinceEpoch}',
          studentId: draft.studentId,
          guardianId: draft.guardianId,
          date: dateOnly(draft.date),
          reason: draft.reason,
          notes: draft.notes.trim().isEmpty ? null : draft.notes.trim(),
          notifySchool: draft.notifySchool,
          notifyMatron: draft.notifyMatron,
          createdAt: DateTime.now(),
        ),
      );
    }
    try {
      final Map<String, dynamic> row = Json.map(
        await _client!
            .from('absence_reports')
            .upsert(draft.toInsert(), onConflict: 'student_id,date')
            .select(_absenceColumns)
            .single(),
      );
      return AbsenceReport.fromMap(row);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تسجيل الغياب.');
    }
  }

  Future<List<AbsenceReport>> absences() async {
    if (_demo) return DemoStore.instance.absencesForGuardian(_uid);
    try {
      final List<dynamic> rows = await _client!
          .from('absence_reports')
          .select(_absenceColumns)
          .eq('guardian_id', _uid)
          .order('date', ascending: false);
      return rows
          .map((dynamic row) => AbsenceReport.fromMap(Json.map(row)))
          .toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل سجل الغياب.');
    }
  }

  /// The captain's run list: the line, its children and today's attendance.
  Future<SchoolRun> captainRun(String lineId) async {
    if (_demo) {
      final SchoolSubscription? line = DemoStore.instance.schoolLineById(lineId);
      if (line == null) throw const AppException('الخط غير موجود.');
      final DateTime now = DateTime.now();
      return SchoolRun(
        line: line,
        students: DemoStore.instance.studentsForLine(lineId),
        attendance: <String, SchoolAttendanceStatus>{
          for (final Student student in DemoStore.instance.studentsForLine(lineId))
            student.id: DemoStore.instance.attendanceFor(student.id, now),
        },
      );
    }
    try {
      final Map<String, dynamic> lineRow = await _client!
          .from('school_subscriptions')
          .select(_subscriptionColumns)
          .eq('id', lineId)
          .single();
      final List<dynamic> studentRows = await _client
          .from('students')
          .select('$_studentColumns, schools(name)')
          .eq('line_id', lineId)
          .eq('active', true)
          .order('name');
      final List<Student> children =
          studentRows.map((dynamic row) => Student.fromMap(Json.map(row))).toList();
      final String day = dateOnly(DateTime.now()).toIso8601String().split('T').first;
      final List<dynamic> attendanceRows = await _client
          .from('school_attendance')
          .select(_attendanceColumns)
          .eq('line_id', lineId)
          .eq('date', day);
      return SchoolRun(
        line: SchoolSubscription.fromMap(Json.map(lineRow)),
        students: children,
        attendance: <String, SchoolAttendanceStatus>{
          for (final dynamic row in attendanceRows)
            Json.str(Json.map(row)['student_id']): SchoolAttendanceStatusX.fromName(
              Json.strOrNull(Json.map(row)['status']),
            ),
        },
      );
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل خط المدرسة.');
    }
  }

  Future<SchoolRun> markAttendance({
    required String lineId,
    required String studentId,
    required SchoolAttendanceStatus status,
  }) async {
    if (_demo) {
      DemoStore.instance.markAttendance(studentId, DateTime.now(), status);
      return captainRun(lineId);
    }
    try {
      final String day = dateOnly(DateTime.now()).toIso8601String().split('T').first;
      await _client!.from('school_attendance').upsert(
        <String, dynamic>{
          'line_id': lineId,
          'student_id': studentId,
          'date': day,
          'status': status.apiValue,
          'marked_by': _uid,
        },
        onConflict: 'student_id,date',
      );
      return await captainRun(lineId);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تسجيل حضور الطالب.');
    }
  }

  Future<List<ParentMessage>> messages(String lineId) async {
    if (_demo) return DemoStore.instance.parentMessagesFor(lineId);
    try {
      final List<dynamic> rows = await _client!
          .from('parent_messages')
          .select(_parentMessageColumns)
          .eq('line_id', lineId)
          .order('created_at');
      return rows.map((dynamic row) {
        final Map<String, dynamic> map = Json.map(row);
        return ParentMessage.fromMap(<String, dynamic>{
          ...map,
          'mine': Json.str(map['sender_id']) == _uid,
        });
      }).toList(growable: false);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحميل رسائل الخط.');
    }
  }

  Future<void> sendMessage(String lineId, String body) async {
    final String text = body.trim();
    if (text.isEmpty) return;
    if (_demo) {
      DemoStore.instance.sendParentMessage(
        lineId: lineId,
        senderName: 'ولي الأمر',
        body: text,
      );
      return;
    }
    try {
      await _client!.from('parent_messages').insert(<String, dynamic>{
        'line_id': lineId,
        'sender_id': _uid,
        'sender_name': 'ولي الأمر',
        'body': text,
      });
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال الرسالة.');
    }
  }
}
