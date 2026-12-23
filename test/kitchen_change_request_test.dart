import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/features/kitchens/data/demo_kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/data/kitchen_repository.dart';
import 'package:tawsellni/features/kitchens/domain/entities/kitchen_models.dart';

/// Every change to a live shop goes to the operator.
///
/// These tests pin the client half of that rule: only the allowed keys can ever
/// reach the payload, a request carries what the settings screen needs to draw
/// its four states, and a second request cannot be stacked behind the first.
void main() {
  test('the payload can only carry the allow-listed keys', () {
    const KitchenChangeDraft draft = KitchenChangeDraft(
      name: '  مطبخ الوعد  ',
      area: 'الجيزة',
      minOrder: 50,
      prepMinutes: 40,
      photoUrls: <String>['https://example.invalid/a.jpg'],
    );
    final Map<String, dynamic> payload = draft.toPayload();

    expect(payload['name'], 'مطبخ الوعد', reason: 'trimmed');
    expect(payload.keys.every(kKitchenChangeFields.contains), isTrue);
    // The things that are the platform's, not hers, cannot get in even if a
    // caller tries: the draft has no field for them at all.
    expect(payload.containsKey('commission_pct'), isFalse);
    expect(payload.containsKey('status'), isFalse);
    expect(payload.containsKey('phone'), isFalse);
  });

  test('an address travels as one group', () {
    const KitchenChangeDraft streetOnly = KitchenChangeDraft(streetAddress: 'شارع النيل 5');
    expect(streetOnly.firstProblem, 'missing_location');
    const KitchenChangeDraft full = KitchenChangeDraft(
      streetAddress: 'شارع النيل 5',
      lat: 30.01,
      lng: 31.2,
    );
    expect(full.firstProblem, isNull);
    expect(full.toPayload().keys, containsAll(<String>['street_address', 'lat', 'lng']));
  });

  test('an empty draft is not a request', () {
    expect(const KitchenChangeDraft().firstProblem, 'empty_cart');
    expect(const KitchenChangeDraft(name: 'م').firstProblem, 'missing_name');
  });

  test('a request carries its state and the operator note', () {
    final KitchenChangeRequest request = KitchenChangeRequest.fromMap(<String, dynamic>{
      'id': 'r1',
      'kitchen_id': 'k1',
      'status': 'rejected',
      'payload': <String, dynamic>{'name': 'مطبخ تاني'},
      'admin_note': 'الاسم الجديد مش واضح',
      'created_at': '2026-12-23T14:00:00Z',
      'reviewed_at': '2026-12-23T15:00:00Z',
    });
    expect(request.status, KitchenChangeStatus.rejected);
    expect(request.isRejected, isTrue);
    expect(request.adminNote, 'الاسم الجديد مش واضح');
    expect(request.submittedAt, isNotNull);
    expect(request.reviewedAt, isNotNull);
    // A rejected request can be corrected, not retyped.
    expect(KitchenChangeDraft.fromPayload(request.payload).name, 'مطبخ تاني');
  });

  test('one pending request at a time, and withdraw clears it', () async {
    final KitchenRepository repo = DemoKitchenRepository();
    await repo.submitKitchenChange('kitchen-umm-salma', const KitchenChangeDraft(name: 'مطبخ الوعد'));
    expect((await repo.myKitchenChangeRequests()).single.isPending, isTrue);

    await expectLater(
      repo.submitKitchenChange('kitchen-umm-salma', const KitchenChangeDraft(area: 'فيصل')),
      throwsA(isA<KitchenException>().having((KitchenException e) => e.code, 'code', 'already_pending')),
    );

    final String id = (await repo.myKitchenChangeRequests()).single.id;
    await repo.withdrawKitchenChange(id);
    expect(await repo.myKitchenChangeRequests(), isEmpty);
    // And a new one is allowed again.
    await repo.submitKitchenChange('kitchen-umm-salma', const KitchenChangeDraft(area: 'فيصل'));
    expect((await repo.myKitchenChangeRequests()).single.payload['area'], 'فيصل');
  });
}
