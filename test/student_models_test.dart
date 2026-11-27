import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/school/domain/entities/school_models.dart';
import 'package:tawsellni/features/school/domain/entities/student_models.dart';

import 'support/school_harness.dart';

Student student({
  String id = 's1',
  String? lineId = youssefLineId,
  String name = 'يوسف أحمد',
  DateTime? birthDate,
}) =>
    Student(
      id: id,
      guardianId: 'g1',
      lineId: lineId,
      schoolId: 'school-nile',
      schoolName: 'مدرسة النيل',
      name: name,
      grade: 'الصف الثالث',
      birthDate: birthDate,
      pickupAddress: 'شارع 9',
      pickupLat: 30.01,
      pickupLng: 31.24,
    );

EmergencyContact contact(String phone) =>
    EmergencyContact(name: 'أحمد', phone: phone);

void main() {
  group('student phase', () {
    test('attendance wins over the clock', () {
      final SchoolSubscription line = demoLine(youssefLineId);
      final DateTime afterStart = DateTime(2026, 11, 22, 9);
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.absent,
          line: line,
          now: afterStart,
        ),
        StudentPhase.absent,
      );
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.droppedOff,
          line: line,
          now: afterStart,
        ),
        StudentPhase.home,
      );
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.pickedUp,
          line: line,
          now: afterStart,
        ),
        StudentPhase.onBus,
      );
    });

    test('before the departure time the child waits, after it at school', () {
      final SchoolSubscription line = demoLine(youssefLineId); // 06:45
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.pending,
          line: line,
          now: DateTime(2026, 11, 22, 6, 30),
        ),
        StudentPhase.waiting,
      );
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.pending,
          line: line,
          now: DateTime(2026, 11, 22, 8),
        ),
        StudentPhase.atSchool,
      );
    });

    test('a child without a line always waits', () {
      expect(
        studentPhaseAt(
          attendance: SchoolAttendanceStatus.pending,
          line: null,
          now: DateTime(2026, 11, 22, 9),
        ),
        StudentPhase.waiting,
      );
    });

    test('buildStudentTrip carries the line contacts and progress', () {
      final StudentTrip trip = buildStudentTrip(
        student: student(),
        line: demoLine(youssefLineId),
        attendance: SchoolAttendanceStatus.pickedUp,
        now: DateTime(2026, 11, 22, 8),
      );
      expect(trip.phase, StudentPhase.onBus);
      expect(trip.progress, StudentPhase.onBus.progress);
      expect(trip.captainName, isNotEmpty);
      expect(trip.matronPhone, '01111222333');
      expect(trip.contactPhone, trip.matronPhone);
      expect(trip.hasContact, isTrue);
    });
  });

  group('invoices', () {
    SchoolInvoice invoice({
      InvoiceStatus status = InvoiceStatus.pending,
      DateTime? dueDate,
    }) =>
        SchoolInvoice(
          id: 'i1',
          studentId: 's1',
          guardianId: 'g1',
          studentName: 'يوسف',
          schoolName: 'النيل',
          period: InvoicePeriod.monthly,
          amount: 960,
          discount: 96,
          total: 864,
          status: status,
          dueDate: dueDate ?? DateTime(2026, 11, 30),
        );

    test('an unpaid bill past its due date reads as overdue', () {
      final DateTime now = DateTime(2026, 11, 22, 15);
      final SchoolInvoice late = invoice(dueDate: DateTime(2026, 11, 15));
      expect(late.statusOn(now), InvoiceStatus.overdue);
      expect(late.daysLate(now), 7);
      expect(invoice().statusOn(now), InvoiceStatus.pending);
      expect(invoice().daysLate(now), 0);
    });

    test('a paid bill never turns overdue', () {
      final SchoolInvoice paid =
          invoice(status: InvoiceStatus.paid, dueDate: DateTime(2026, 1, 1));
      expect(paid.statusOn(DateTime(2026, 11, 22)), InvoiceStatus.paid);
      expect(paid.isPaid, isTrue);
    });

    test('periods carry their month count', () {
      expect(InvoicePeriod.monthly.months, 1);
      expect(InvoicePeriod.quarterly.months, 3);
      expect(InvoicePeriod.annual.months, 9);
      expect(InvoicePeriodX.fromName('annual'), InvoicePeriod.annual);
    });
  });

  group('student draft', () {
    final DateTime today = DateTime(2026, 11, 22);

    StudentDraft draft({
      String name = 'يوسف أحمد',
      String schoolId = 'school-nile',
      double lat = 30.01,
      List<EmergencyContact>? contacts,
      DateTime? birthDate,
    }) =>
        StudentDraft(
          guardianId: 'g1',
          name: name,
          grade: 'الثالث',
          schoolId: schoolId,
          schoolName: 'النيل',
          plan: InvoicePeriod.monthly,
          pickupLat: lat,
          pickupLng: lat,
          pickupAddress: lat == 0 ? '' : 'شارع 9',
          emergencyContacts: contacts ?? <EmergencyContact>[contact('01012345678')],
          birthDate: birthDate,
        );

    test('accepts a complete draft', () {
      expect(draft().validate(today), isNull);
    });

    test('rejects a short name, a missing school and a missing pickup', () {
      expect(draft(name: 'يو').validate(today), contains('اسم الطالب'));
      expect(draft(schoolId: '').validate(today), contains('المدرسة'));
      expect(draft(lat: 0).validate(today), contains('مكان سكن'));
    });

    test('rejects a bad emergency number and an empty contact name', () {
      expect(
        draft(contacts: <EmergencyContact>[contact('12345')]).validate(today),
        contains('رقم الطوارئ'),
      );
      expect(
        draft(contacts: <EmergencyContact>[const EmergencyContact(name: '', phone: '01012345678')])
            .validate(today),
        contains('اسم جهة الاتصال'),
      );
      expect(draft(contacts: const <EmergencyContact>[]).validate(today),
          contains('رقم طوارئ'));
    });

    test('rejects a birth date in the future', () {
      expect(
        draft(birthDate: today.add(const Duration(days: 1))).validate(today),
        contains('المستقبل'),
      );
    });
  });

  group('absence draft', () {
    final DateTime today = DateTime(2026, 11, 22);

    AbsenceDraft draft({
      DateTime? date,
      AbsenceReason reason = AbsenceReason.sick,
      String notes = '',
    }) =>
        AbsenceDraft(
          studentId: 's1',
          guardianId: 'g1',
          date: date ?? today,
          reason: reason,
          notes: notes,
        );

    test('accepts today and the previous seven days', () {
      expect(draft().validate(today), isNull);
      expect(
        draft(date: today.subtract(const Duration(days: 7))).validate(today),
        isNull,
      );
    });

    test('rejects the future and anything older than seven days', () {
      expect(
        draft(date: today.add(const Duration(days: 1))).validate(today),
        contains('قادم'),
      );
      expect(
        draft(date: today.subtract(const Duration(days: 8))).validate(today),
        contains('٧ أيام'),
      );
    });

    test('«سبب آخر» needs a written reason', () {
      expect(
        draft(reason: AbsenceReason.other).validate(today),
        contains('اكتب سبب الغياب'),
      );
      expect(
        draft(reason: AbsenceReason.other, notes: 'ظرف عائلي').validate(today),
        isNull,
      );
    });

    test('the insert payload uses the wire reason and the date only', () {
      final Map<String, dynamic> row = draft(
        reason: AbsenceReason.travel,
        notes: ' سفر ',
      ).toInsert();
      expect(row['reason'], 'travel');
      expect(row['date'], '2026-11-22');
      expect(row['notes'], 'سفر');
    });
  });

  group('captain run', () {
    test('progress counts every handled child and completes at the end', () {
      final SchoolRun run = SchoolRun(
        line: demoLine(youssefLineId),
        students: <Student>[student(id: 'a'), student(id: 'b')],
      );
      expect(run.handled, 0);
      expect(run.progress, 0);
      expect(run.complete, isFalse);

      final SchoolRun half = SchoolRun(
        line: run.line,
        students: run.students,
        attendance: <String, SchoolAttendanceStatus>{
          'a': SchoolAttendanceStatus.pickedUp,
        },
      );
      expect(half.handled, 1);
      expect(half.progress, 0.5);
      expect(half.statusOf('b'), SchoolAttendanceStatus.pending);

      final SchoolRun done = SchoolRun(
        line: run.line,
        students: run.students,
        attendance: <String, SchoolAttendanceStatus>{
          'a': SchoolAttendanceStatus.pickedUp,
          'b': SchoolAttendanceStatus.absent,
        },
      );
      expect(done.complete, isTrue);
      expect(done.progress, 1);
    });

    test('an empty run is never complete', () {
      final SchoolRun run =
          SchoolRun(line: demoLine(youssefLineId), students: const <Student>[]);
      expect(run.progress, 0);
      expect(run.complete, isFalse);
    });
  });
}
