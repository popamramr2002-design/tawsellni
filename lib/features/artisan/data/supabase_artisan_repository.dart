import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/entities/artisan_models.dart';
import 'artisan_repository.dart';

/// The real صنايعي customer repository: `artisan_requests` and `artisan_quotes`
/// (migration 20270351).
///
/// The customer's own number lives on the request and is never copied onto the
/// order; the order is written by `artisan_accept_quote` from the accepted
/// quote, so there is one amount in one place.
class SupabaseArtisanRepository implements ArtisanRepository {
  SupabaseArtisanRepository({required this.client, required this.userId});

  final SupabaseClient client;
  final String userId;

  static const String _requestColumns =
      'id, title, description, address, expected_price, status, created_at';
  static const String _quoteColumns =
      'id, request_id, artisan_id, amount, note, status, expires_at';

  @override
  Future<ArtisanRequest> postRequest(ArtisanRequestDraft draft) async {
    if (!draft.isComplete) {
      throw const ArtisanException(ArtisanFailure.invalidDraft);
    }
    if (userId.isEmpty) {
      throw const ArtisanException(ArtisanFailure.notSignedIn);
    }

    final Map<String, dynamic> row = await client
        .from('artisan_requests')
        .insert(<String, dynamic>{
          'rider_id': userId,
          'service_id': await _artisanServiceId(),
          'title': draft.title.trim(),
          'description': draft.description.trim(),
          'address': draft.address.trim(),
          'expected_price': draft.expectedPrice,
        })
        .select(_requestColumns)
        .single();

    return _toRequest(row, const <ArtisanQuote>[]);
  }

  @override
  Stream<List<ArtisanRequest>> watchMyRequests() => client
      .from('artisan_requests')
      .stream(primaryKey: <String>['id'])
      .eq('rider_id', userId)
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> sorted = <Map<String, dynamic>>[...rows]
          ..sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
              '${b['created_at']}'.compareTo('${a['created_at']}'));
        final List<ArtisanRequest> out = <ArtisanRequest>[];
        for (final Map<String, dynamic> row in sorted) {
          out.add(_toRequest(row, await _quotesFor('${row['id']}')));
        }
        return out;
      });

  @override
  Future<void> cancelRequest(String requestId) async {
    await client.from('artisan_requests').update(<String, dynamic>{
      'status': 'cancelled',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', requestId).eq('rider_id', userId);
  }

  @override
  Future<void> acceptQuote(String quoteId) async {
    await client.rpc('artisan_accept_quote', params: <String, dynamic>{
      'p_quote_id': quoteId,
    });
  }

  @override
  Stream<List<ArtisanRequest>> watchOpenRequests() => client
      .from('artisan_requests')
      .stream(primaryKey: <String>['id'])
      .eq('status', 'searching')
      .asyncMap((List<Map<String, dynamic>> rows) async {
        final List<Map<String, dynamic>> sorted = <Map<String, dynamic>>[...rows]
          ..sort((Map<String, dynamic> a, Map<String, dynamic> b) =>
              '${b['created_at']}'.compareTo('${a['created_at']}'));
        final List<ArtisanRequest> out = <ArtisanRequest>[];
        for (final Map<String, dynamic> row in sorted) {
          out.add(_toRequest(row, await _quotesFor('${row['id']}')));
        }
        return out;
      });

  @override
  Future<void> sendQuote(
    String requestId, {
    required double amount,
    String note = '',
  }) async {
    if (amount <= 0) {
      throw const ArtisanException(ArtisanFailure.invalidDraft);
    }
    await client.rpc('artisan_quote', params: <String, dynamic>{
      'p_request_id': requestId,
      'p_amount': amount,
      'p_note': note.trim().isEmpty ? null : note.trim(),
    });
  }

  Future<List<ArtisanQuote>> _quotesFor(String requestId) async {
    final List<dynamic> rows = await client
        .from('artisan_quotes')
        .select(_quoteColumns)
        .eq('request_id', requestId)
        .order('created_at');
    return <ArtisanQuote>[
      for (final dynamic row in rows)
        if (row is Map<String, dynamic>) _toQuote(row),
    ];
  }

  /// The artisan service row's id, read once per post. A deployment without it
  /// cannot take a request, and saying so beats writing a row with a null
  /// service.
  Future<String> _artisanServiceId() async {
    final Map<String, dynamic>? row = await client
        .from('services')
        .select('id')
        .eq('code', 'artisan')
        .maybeSingle();
    final String? id = row?['id'] as String?;
    if (id == null || id.isEmpty) {
      throw const ArtisanException(ArtisanFailure.notFound);
    }
    return id;
  }

  ArtisanRequest _toRequest(Map<String, dynamic> row, List<ArtisanQuote> quotes) =>
      ArtisanRequest(
        id: '${row['id']}',
        title: '${row['title'] ?? ''}',
        description: '${row['description'] ?? ''}',
        address: '${row['address'] ?? ''}',
        expectedPrice: _dbl(row['expected_price']),
        status: ArtisanRequestStatus.fromDb(row['status']),
        createdAt: DateTime.tryParse('${row['created_at']}')?.toLocal() ?? DateTime.now(),
        quotes: quotes,
      );

  ArtisanQuote _toQuote(Map<String, dynamic> row) => ArtisanQuote(
        id: '${row['id']}',
        requestId: '${row['request_id']}',
        artisanId: '${row['artisan_id']}',
        amount: _dbl(row['amount']),
        note: '${row['note'] ?? ''}',
        status: '${row['status'] ?? 'pending'}',
        expiresAt: DateTime.tryParse('${row['expires_at']}')?.toLocal() ?? DateTime.now(),
      );

  double _dbl(Object? raw) => switch (raw) {
        final num n => n.toDouble(),
        final String s => double.tryParse(s) ?? 0,
        _ => 0,
      };
}
