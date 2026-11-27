import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/project_credentials.dart';

/// What a connection test learned about the project.
enum ProbeStatus {
  /// Reached PostgREST and the schema answered correctly.
  ok,

  /// Reached the project, but `public.services` is missing: migrations were not
  /// pushed yet. The credentials are correct, the database is empty.
  schemaMissing,

  /// 401/403 — the key is wrong, revoked, or belongs to another project.
  unauthorized,

  /// DNS/network/timeout — wrong URL or no internet.
  unreachable,

  /// Anything else (5xx, unexpected body).
  serverError,
}

class ProbeResult {
  const ProbeResult({
    required this.status,
    required this.message,
    this.serviceCount,
    this.statusCode,
  });

  final ProbeStatus status;
  final String message;
  final int? serviceCount;
  final int? statusCode;

  /// Credentials look usable (the request was authenticated).
  bool get reachable => status == ProbeStatus.ok || status == ProbeStatus.schemaMissing;

  bool get isSuccess => status == ProbeStatus.ok;

  static const ProbeResult unknown = ProbeResult(
    status: ProbeStatus.serverError,
    message: 'لم يُجرَ اختبار الاتصال بعد',
  );
}

/// Calls the project's REST endpoint with the publishable key.
///
/// Read-only on purpose: `GET /rest/v1/services?select=id&limit=5`. It proves
/// three things at once — the URL resolves, the key is accepted, and the schema
/// from this repo exists.
class ProjectProbe {
  ProjectProbe({http.Client? httpClient, this.timeout = const Duration(seconds: 8)})
      : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  Future<ProbeResult> check(ProjectCredentials credentials) async {
    final Uri uri;
    try {
      uri = Uri.parse('${credentials.url}/rest/v1/services?select=id&limit=5');
    } catch (_) {
      return const ProbeResult(
        status: ProbeStatus.unreachable,
        message: 'رابط المشروع غير صالح',
      );
    }

    try {
      final http.Response response = await _http.get(
        uri,
        headers: <String, String>{
          'apikey': credentials.anonKey,
          'Authorization': 'Bearer ${credentials.anonKey}',
          'Accept': 'application/json',
        },
      ).timeout(timeout);

      final String body = response.body;

      if (response.statusCode == 200) {
        int count = 0;
        try {
          final Object? decoded = jsonDecode(body);
          if (decoded is List) count = decoded.length;
        } catch (_) {
          // A 200 with a non-list body still means the key works.
        }
        return ProbeResult(
          status: ProbeStatus.ok,
          statusCode: 200,
          serviceCount: count,
          message: count == 0
              ? 'اتصال ناجح، لكن كتالوج الخدمات فارغ — طبّق البذور (seed)'
              : 'اتصال ناجح — $count خدمة متاحة',
        );
      }

      if (response.statusCode == 401 || response.statusCode == 403) {
        return ProbeResult(
          status: ProbeStatus.unauthorized,
          statusCode: response.statusCode,
          message: 'المفتاح مرفوض (${response.statusCode}). تأكد أنه anon/publishable لنفس المشروع',
        );
      }

      // PostgREST answers 404 + code 42P01 when the table does not exist yet.
      if (body.contains('42P01') ||
          body.contains('does not exist') ||
          body.contains('relation')) {
        return ProbeResult(
          status: ProbeStatus.schemaMissing,
          statusCode: response.statusCode,
          message: 'المفتاح صحيح لكن الجداول غير موجودة — نفّذ supabase db push',
        );
      }

      return ProbeResult(
        status: ProbeStatus.serverError,
        statusCode: response.statusCode,
        message: 'رد غير متوقع من الخادم (${response.statusCode})',
      );
    } on TimeoutException {
      return ProbeResult(
        status: ProbeStatus.unreachable,
        message: 'انتهت المهلة (${timeout.inSeconds} ثانية) — تحقق من الرابط والشبكة',
      );
    } catch (error) {
      return ProbeResult(
        status: ProbeStatus.unreachable,
        message: 'تعذّر الوصول إلى المشروع: $error',
      );
    }
  }
}
