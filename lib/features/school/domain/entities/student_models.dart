import 'package:material_ui/material_ui.dart';

import '../../../../core/format/numbers.dart';
import '../../../../core/utils/json_utils.dart';
import 'school_models.dart';

/// One backup number the captain or the matron can call when the guardian is
/// unreachable. A student registers with at least one.
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone, this.relation = ''});

  final String name;
  final String phone;
  final String relation;

  factory EmergencyContact.fromMap(Map<String, dynamic> map) => EmergencyContact(
        name: Json.str(map['name']),
        phone: Json.str(map['phone']),
        relation: Json.str(map['relation']),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'name': name,
        'phone': phone,
        'relation': relation,
      };
}

/// A child registered by a guardian on one school line.
///
/// Mirrors `students` (0027, extended by 0036). [lineId] is the
/// `school_subscriptions` seat the child actually rides, which is where the
/// schedule, price and captain live; `route_id` stays reserved for the
/// admin-managed `school_routes`.
class Student {
  const Student({
    required this.id,
    required this.guardianId,
    required this.name,
    required this.grade,
    required this.schoolId,
    required this.schoolName,
    this.lineId,
    this.photoUrl,
    this.birthDate,
    this.gender,
    this.bloodType,
    this.medicalNotes,
    this.pickupAddress = '',
    this.pickupLat = 0,
    this.pickupLng = 0,
    this.emergencyContacts = const <EmergencyContact>[],
    this.active = true,
    this.createdAt,
  });

  final String id;
  final String guardianId;
  final String? lineId;
  final String schoolId;
  final String schoolName;
  final String name;
  final String grade;
  final String? photoUrl;
  final DateTime? birthDate;

  /// 'male' / 'female'; null when the guardian skipped it.
  final String? gender;
  final String? bloodType;
  final String? medicalNotes;
  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;
  final List<EmergencyContact> emergencyContacts;
  final bool active;
  final DateTime? createdAt;

  bool get hasLine => (lineId ?? '').isNotEmpty;

  String get initial => name.trim().isEmpty ? '؟' : name.trim().characters.first;

  factory Student.fromMap(Map<String, dynamic> map) => Student(
        id: Json.str(map['id']),
        guardianId: Json.str(map['guardian_id']),
        lineId: Json.strOrNull(map['line_id']),
        schoolId: Json.str(map['school_id']),
        schoolName: Json.str(
          map['school_name'],
          Json.str(Json.map(map['schools'])['name']),
        ),
        name: Json.str(map['name']),
        grade: Json.str(map['grade']),
        photoUrl: Json.strOrNull(map['photo_url']),
        birthDate: Json.dateOrNull(map['birth_date']),
        gender: Json.strOrNull(map['gender']),
        bloodType: Json.strOrNull(map['blood_type']),
        medicalNotes: Json.strOrNull(map['medical_notes']),
        pickupAddress: Json.str(map['pickup_address']),
        pickupLat: Json.dbl(map['pickup_lat']),
        pickupLng: Json.dbl(map['pickup_lng']),
        emergencyContacts:
            Json.maps(map['emergency_contacts']).map(EmergencyContact.fromMap).toList(),
        active: Json.boolean(map['active'], true),
        createdAt: Json.dateOrNull(map['created_at']),
      );
}

/// Everything `/school/add-student` collects, validated before it leaves the
/// screen so the same Arabic reason appears in demo and against Supabase.
class StudentDraft {
  const StudentDraft({
    required this.guardianId,
    required this.name,
    required this.grade,
    required this.schoolId,
    required this.schoolName,
    required this.plan,
    this.lineId,
    this.birthDate,
    this.gender,
    this.bloodType,
    this.medicalNotes,
    this.pickupAddress = '',
    this.pickupLat = 0,
    this.pickupLng = 0,
    this.emergencyContacts = const <EmergencyContact>[],
  });

  final String guardianId;
  final String? lineId;
  final String name;
  final String grade;
  final String schoolId;
  final String schoolName;
  final InvoicePeriod plan;
  final DateTime? birthDate;
  final String? gender;
  final String? bloodType;
  final String? medicalNotes;
  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;
  final List<EmergencyContact> emergencyContacts;

  /// Arabic reason for the first broken rule, or null when the draft is usable.
  String? validate(DateTime today) {
    if (name.trim().length < 3) return 'اكتب اسم الطالب بالكامل.';
    if (grade.trim().isEmpty) return 'اختر الصف الدراسي.';
    if (schoolId.trim().isEmpty) return 'اختر المدرسة.';
    if (!hasPickup) return 'حدد مكان سكن الطالب على الخريطة.';
    final DateTime? born = birthDate;
    if (born != null && born.isAfter(today)) return 'تاريخ الميلاد لا يمكن أن يكون في المستقبل.';
    if (emergencyContacts.isEmpty) return 'أضف رقم طوارئ واحدًا على الأقل.';
    for (final EmergencyContact contact in emergencyContacts) {
      if (contact.name.trim().isEmpty) return 'اكتب اسم جهة الاتصال في الطوارئ.';
      if (!_phonePattern.hasMatch(contact.phone)) {
        return 'رقم الطوارئ لازم يكون ١١ رقمًا ويبدأ بـ 01.';
      }
    }
    return null;
  }

  bool get hasPickup => pickupLat != 0 || pickupLng != 0;

  StudentDraft copyWith({String? lineId}) => StudentDraft(
        guardianId: guardianId,
        name: name,
        grade: grade,
        schoolId: schoolId,
        schoolName: schoolName,
        plan: plan,
        lineId: lineId ?? this.lineId,
        birthDate: birthDate,
        gender: gender,
        bloodType: bloodType,
        medicalNotes: medicalNotes,
        pickupAddress: pickupAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        emergencyContacts: emergencyContacts,
      );

  static final RegExp _phonePattern = RegExp(r'^01[0-9]{9}$');

  /// Used by the demo store: the row it would have read back from the database.
  Student toStudent(String id, DateTime createdAt) => Student(
        id: id,
        guardianId: guardianId,
        lineId: lineId,
        schoolId: schoolId,
        schoolName: schoolName,
        name: name.trim(),
        grade: grade.trim(),
        birthDate: birthDate,
        gender: gender,
        bloodType: bloodType,
        medicalNotes: medicalNotes,
        pickupAddress: pickupAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        emergencyContacts: emergencyContacts,
        createdAt: createdAt,
      );

  Map<String, dynamic> toInsert() => <String, dynamic>{
        'guardian_id': guardianId,
        'line_id': lineId,
        'school_id': schoolId,
        'name': name.trim(),
        'grade': grade.trim(),
        'birth_date': birthDate?.toIso8601String().split('T').first,
        'gender': gender,
        'blood_type': bloodType,
        'medical_notes': medicalNotes,
        'pickup_address': pickupAddress,
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'emergency_contacts':
            emergencyContacts.map((EmergencyContact contact) => contact.toMap()).toList(),
        'active': true,
      };
}

enum InvoicePeriod { monthly, quarterly, annual }

extension InvoicePeriodX on InvoicePeriod {
  String get label => switch (this) {
        InvoicePeriod.monthly => 'شهري',
        InvoicePeriod.quarterly => 'فصلي',
        InvoicePeriod.annual => 'سنوي',
      };

  /// Months covered by one invoice. School-level discounts for the longer
  /// plans live in `schools.quarterly_price` / `annual_price` and are applied
  /// by billing, not guessed here.
  int get months => switch (this) {
        InvoicePeriod.monthly => 1,
        InvoicePeriod.quarterly => 3,
        InvoicePeriod.annual => 9,
      };

  static InvoicePeriod fromName(String? value) => switch (value) {
        'quarterly' => InvoicePeriod.quarterly,
        'annual' => InvoicePeriod.annual,
        _ => InvoicePeriod.monthly,
      };
}

enum InvoiceStatus { pending, paid, overdue, cancelled, refunded }

extension InvoiceStatusX on InvoiceStatus {
  String get label => switch (this) {
        InvoiceStatus.pending => 'غير مدفوعة',
        InvoiceStatus.paid => 'مدفوعة',
        InvoiceStatus.overdue => 'متأخرة',
        InvoiceStatus.cancelled => 'ملغاة',
        InvoiceStatus.refunded => 'مستردة',
      };

  bool get isOpen => this == InvoiceStatus.pending || this == InvoiceStatus.overdue;

  static InvoiceStatus fromName(String? value) => switch (value) {
        'paid' => InvoiceStatus.paid,
        'overdue' => InvoiceStatus.overdue,
        'cancelled' => InvoiceStatus.cancelled,
        'refunded' => InvoiceStatus.refunded,
        _ => InvoiceStatus.pending,
      };
}

/// One school bill for one child (mirrors `school_invoices`, 0027).
class SchoolInvoice {
  const SchoolInvoice({
    required this.id,
    required this.studentId,
    required this.guardianId,
    required this.studentName,
    required this.schoolName,
    required this.period,
    required this.amount,
    required this.discount,
    required this.total,
    required this.status,
    required this.dueDate,
    this.paidAt,
    this.paymentMethod = 'cash',
    this.note,
  });

  final String id;
  final String studentId;
  final String guardianId;
  final String studentName;
  final String schoolName;
  final InvoicePeriod period;
  final double amount;
  final double discount;
  final double total;
  final InvoiceStatus status;
  final DateTime dueDate;
  final DateTime? paidAt;
  final String paymentMethod;
  final String? note;

  bool get isPaid => status == InvoiceStatus.paid;

  /// An unpaid bill past its due date reads as overdue even when the stored
  /// status has not been swept yet.
  InvoiceStatus statusOn(DateTime today) =>
      !isPaid && status.isOpen && dueDate.isBefore(dateOnly(today))
          ? InvoiceStatus.overdue
          : status;

  int daysLate(DateTime today) {
    if (statusOn(today) != InvoiceStatus.overdue) return 0;
    return dateOnly(today).difference(dateOnly(dueDate)).inDays;
  }

  SchoolInvoice copyWith({
    InvoiceStatus? status,
    DateTime? paidAt,
    String? paymentMethod,
  }) =>
      SchoolInvoice(
        id: id,
        studentId: studentId,
        guardianId: guardianId,
        studentName: studentName,
        schoolName: schoolName,
        period: period,
        amount: amount,
        discount: discount,
        total: total,
        status: status ?? this.status,
        dueDate: dueDate,
        paidAt: paidAt ?? this.paidAt,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        note: note,
      );

  factory SchoolInvoice.fromMap(Map<String, dynamic> map) => SchoolInvoice(
        id: Json.str(map['id']),
        studentId: Json.str(map['student_id']),
        guardianId: Json.str(map['guardian_id']),
        studentName: Json.str(
          map['student_name'],
          Json.str(Json.map(map['students'])['name']),
        ),
        schoolName: Json.str(map['school_name']),
        period: InvoicePeriodX.fromName(Json.strOrNull(map['period'])),
        amount: Json.dbl(map['amount']),
        discount: Json.dbl(map['discount']),
        total: Json.dbl(map['total']),
        status: InvoiceStatusX.fromName(Json.strOrNull(map['status'])),
        dueDate: Json.date(map['due_date']),
        paidAt: Json.dateOrNull(map['paid_at']),
        paymentMethod: Json.str(map['payment_method'], 'cash'),
        note: Json.strOrNull(map['note']),
      );
}

/// Midnight of [value] in local time, so «today» comparisons ignore the clock.
DateTime dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

enum AbsenceReason { sick, travel, emergency, other }

extension AbsenceReasonX on AbsenceReason {
  String get label => switch (this) {
        AbsenceReason.sick => 'مرض',
        AbsenceReason.travel => 'سفر',
        AbsenceReason.emergency => 'ظرف طارئ',
        AbsenceReason.other => 'سبب آخر',
      };

  String get apiValue => name;

  static AbsenceReason fromName(String? value) => switch (value) {
        'travel' => AbsenceReason.travel,
        'emergency' => AbsenceReason.emergency,
        'other' => AbsenceReason.other,
        _ => AbsenceReason.sick,
      };
}

/// A guardian's notice that a child will not ride on [date].
class AbsenceReport {
  const AbsenceReport({
    required this.id,
    required this.studentId,
    required this.guardianId,
    required this.date,
    required this.reason,
    this.notes,
    this.notifySchool = true,
    this.notifyMatron = true,
    this.createdAt,
  });

  final String id;
  final String studentId;
  final String guardianId;
  final DateTime date;
  final AbsenceReason reason;
  final String? notes;
  final bool notifySchool;
  final bool notifyMatron;
  final DateTime? createdAt;

  factory AbsenceReport.fromMap(Map<String, dynamic> map) => AbsenceReport(
        id: Json.str(map['id']),
        studentId: Json.str(map['student_id']),
        guardianId: Json.str(map['guardian_id']),
        date: Json.date(map['date']),
        reason: AbsenceReasonX.fromName(Json.strOrNull(map['reason'])),
        notes: Json.strOrNull(map['notes']),
        notifySchool: Json.boolean(map['notify_school'], true),
        notifyMatron: Json.boolean(map['notify_matron'], true),
        createdAt: Json.dateOrNull(map['created_at']),
      );
}

/// Payload of `/parent/absence/:studentId`.
class AbsenceDraft {
  const AbsenceDraft({
    required this.studentId,
    required this.guardianId,
    required this.date,
    required this.reason,
    this.notes = '',
    this.notifySchool = true,
    this.notifyMatron = true,
  });

  final String studentId;
  final String guardianId;
  final DateTime date;
  final AbsenceReason reason;
  final String notes;
  final bool notifySchool;
  final bool notifyMatron;

  /// The window the app accepts: today and the [maxDaysBack] days before it.
  static const int maxDaysBack = 7;

  /// The app accepts today and the previous [maxDaysBack] days, no future dates.
  String? validate(DateTime today) {
    final DateTime day = dateOnly(date);
    if (day.isAfter(dateOnly(today))) return 'لا يمكن تسجيل غياب بتاريخ قادم.';
    if (dateOnly(today).difference(day).inDays > maxDaysBack) {
      return 'يمكن تسجيل الغياب حتى ${Numbers.number(maxDaysBack)} أيام للخلف.';
    }
    if (reason == AbsenceReason.other && notes.trim().isEmpty) {
      return 'اكتب سبب الغياب.';
    }
    return null;
  }

  Map<String, dynamic> toInsert() => <String, dynamic>{
        'student_id': studentId,
        'guardian_id': guardianId,
        'date': dateOnly(date).toIso8601String().split('T').first,
        'reason': reason.apiValue,
        'notes': notes.trim().isEmpty ? null : notes.trim(),
        'notify_school': notifySchool,
        'notify_matron': notifyMatron,
      };
}

/// How the line marks a child during the day (mirrors `school_attendance`).
enum SchoolAttendanceStatus { pending, pickedUp, droppedOff, absent }

extension SchoolAttendanceStatusX on SchoolAttendanceStatus {
  String get label => switch (this) {
        SchoolAttendanceStatus.pending => 'لم يُسجَّل',
        SchoolAttendanceStatus.pickedUp => 'صعد الحافلة',
        SchoolAttendanceStatus.droppedOff => 'وصل المنزل',
        SchoolAttendanceStatus.absent => 'غائب',
      };

  String get apiValue => switch (this) {
        SchoolAttendanceStatus.pickedUp => 'picked_up',
        SchoolAttendanceStatus.droppedOff => 'dropped_off',
        _ => name,
      };

  IconData get icon => switch (this) {
        SchoolAttendanceStatus.pending => Icons.schedule_rounded,
        SchoolAttendanceStatus.pickedUp => Icons.airport_shuttle_rounded,
        SchoolAttendanceStatus.droppedOff => Icons.home_rounded,
        SchoolAttendanceStatus.absent => Icons.person_off_rounded,
      };

  static SchoolAttendanceStatus fromName(String? value) => switch (value) {
        'picked_up' => SchoolAttendanceStatus.pickedUp,
        'dropped_off' => SchoolAttendanceStatus.droppedOff,
        'absent' => SchoolAttendanceStatus.absent,
        _ => SchoolAttendanceStatus.pending,
      };
}

/// Where the child is in today's school cycle, derived from the line schedule
/// and today's attendance instead of a GPS feed (DEBT-019).
enum StudentPhase { waiting, onBus, atSchool, home, absent }

extension StudentPhaseX on StudentPhase {
  String get label => switch (this) {
        StudentPhase.waiting => 'بانتظار الحافلة',
        StudentPhase.onBus => 'في الحافلة',
        StudentPhase.atSchool => 'في المدرسة',
        StudentPhase.home => 'في المنزل',
        StudentPhase.absent => 'غائب اليوم',
      };

  IconData get icon => switch (this) {
        StudentPhase.waiting => Icons.schedule_rounded,
        StudentPhase.onBus => Icons.airport_shuttle_rounded,
        StudentPhase.atSchool => Icons.school_rounded,
        StudentPhase.home => Icons.home_rounded,
        StudentPhase.absent => Icons.person_off_rounded,
      };

  /// How far the child is through the day, for the progress bar.
  double get progress => switch (this) {
        StudentPhase.waiting => 0,
        StudentPhase.onBus => 0.45,
        StudentPhase.atSchool => 0.8,
        StudentPhase.home => 1,
        StudentPhase.absent => 0,
      };
}

/// Today's view of one child: the line, the phase and who is driving.
class StudentTrip {
  const StudentTrip({
    required this.student,
    required this.phase,
    required this.attendance,
    this.line,
  });

  final Student student;
  final StudentPhase phase;
  final SchoolAttendanceStatus attendance;
  final SchoolSubscription? line;

  String get routeLabel => line?.schoolName ?? student.schoolName;
  String? get captainName => line?.captainName;
  String? get captainPhone => line?.captainPhone;
  String? get matronName => line?.matronName;
  String? get matronPhone => line?.matronPhone;
  String? get morningTime => line?.morningTime;
  String? get returnTime => line?.returnTime;
  double get progress => phase.progress;
  bool get hasContact => (matronPhone ?? captainPhone ?? '').isNotEmpty;

  /// The number the SOS / call button should dial.
  String? get contactPhone => matronPhone ?? captainPhone;
}

/// Derives today's phase. The rules are intentionally simple and testable:
/// attendance first, then the clock, then «at school» as the resting state.
StudentPhase studentPhaseAt({
  required SchoolAttendanceStatus attendance,
  required SchoolSubscription? line,
  required DateTime now,
}) {
  if (attendance == SchoolAttendanceStatus.absent) return StudentPhase.absent;
  if (attendance == SchoolAttendanceStatus.droppedOff) return StudentPhase.home;
  if (attendance == SchoolAttendanceStatus.pickedUp) return StudentPhase.onBus;
  if (line == null) return StudentPhase.waiting;
  final int? start = SchoolPricing.minutesOf(line.morningTime);
  if (start == null) return StudentPhase.waiting;
  final int minutes = now.hour * 60 + now.minute;
  return minutes < start ? StudentPhase.waiting : StudentPhase.atSchool;
}

StudentTrip buildStudentTrip({
  required Student student,
  required DateTime now,
  SchoolSubscription? line,
  SchoolAttendanceStatus attendance = SchoolAttendanceStatus.pending,
}) =>
    StudentTrip(
      student: student,
      line: line,
      attendance: attendance,
      phase: studentPhaseAt(attendance: attendance, line: line, now: now),
    );

/// One message in the guardian ↔ line thread (`/parent/chat/:routeId`).
class ParentMessage {
  const ParentMessage({
    required this.id,
    required this.lineId,
    required this.senderName,
    required this.body,
    required this.mine,
    this.createdAt,
  });

  final String id;
  final String lineId;
  final String senderName;
  final String body;

  /// True for the signed-in guardian, false for the matron / captain.
  final bool mine;
  final DateTime? createdAt;

  factory ParentMessage.fromMap(Map<String, dynamic> map) => ParentMessage(
        id: Json.str(map['id']),
        lineId: Json.str(map['line_id']),
        senderName: Json.str(map['sender_name']),
        body: Json.str(map['body']),
        mine: Json.boolean(map['mine']),
        createdAt: Json.dateOrNull(map['created_at']),
      );
}

/// The captain's view of one line today: the children and their attendance.
class SchoolRun {
  const SchoolRun({
    required this.line,
    required this.students,
    this.attendance = const <String, SchoolAttendanceStatus>{},
  });

  final SchoolSubscription line;
  final List<Student> students;
  final Map<String, SchoolAttendanceStatus> attendance;

  SchoolAttendanceStatus statusOf(String studentId) =>
      attendance[studentId] ?? SchoolAttendanceStatus.pending;

  int get handled => students
      .where((Student student) =>
          statusOf(student.id) != SchoolAttendanceStatus.pending)
      .length;

  int get total => students.length;
  double get progress => total == 0 ? 0 : handled / total;
  bool get complete => total > 0 && handled == total;
}
