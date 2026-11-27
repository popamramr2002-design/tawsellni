import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';

/// One raw call to an Edge Function, kept exactly as the server answered.
///
/// The SDK's `functions.invoke` throws on every non-2xx answer and hides the
/// body behind `FunctionException.details`, which is precisely what a failing
/// OTP needs to show. This class posts the same request with `http` and keeps
/// the status, the body and the duration, even for 401 / 404 / 502.
class EdgeFunctionCall {
  const EdgeFunctionCall({
    required this.name,
    required this.endpoint,
    required this.durationMs,
    this.statusCode,
    this.body = '',
    this.transportError,
  });

  final String name;
  final String endpoint;
  final int durationMs;

  /// Null when the request never reached the server (DNS, CORS, timeout…).
  final int? statusCode;

  /// The response body, untouched — the whole point of this screen.
  final String body;

  final String? transportError;

  bool get delivered => statusCode != null;

  bool get ok => statusCode != null && statusCode! >= 200 && statusCode! < 300;

  /// `delivery_failed`, `invalid_phone`, … when the body is JSON with `error`.
  String? get errorCode {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map) {
        final Object? code = decoded['error'];
        if (code != null && '$code'.isNotEmpty) return '$code';
      }
    } catch (_) {
      // Not JSON: the raw body is the diagnostic.
    }
    return null;
  }

  /// `debug_code` from a `request-otp` answer, when `OTP_DEBUG=true`.
  String? get debugCode {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map) {
        final Object? code = decoded['debug_code'];
        if (code != null && '$code'.isNotEmpty) return '$code';
      }
    } catch (_) {
      // Not JSON.
    }
    return null;
  }

  String get statusLabel {
    if (statusCode != null) return 'HTTP $statusCode';
    return 'تعذّر الوصول';
  }
}

/// Posts to `<project>/functions/v1/<name>` with the same two headers the SDK
/// sends, and never throws: every outcome becomes a value the screen can print.
class EdgeFunctionProbe {
  EdgeFunctionProbe({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 15),
  }) : _http = httpClient ?? http.Client();

  final http.Client _http;
  final Duration timeout;

  Future<EdgeFunctionCall> call(String name, Map<String, dynamic> payload) async {
    final String url = AppConfig.supabaseUrl.trim();
    final String key = AppConfig.supabaseAnonKey.trim();
    final String endpoint = url.isEmpty ? name : '$url/functions/v1/$name';

    if (url.isEmpty || key.isEmpty) {
      return EdgeFunctionCall(
        name: name,
        endpoint: endpoint,
        durationMs: 0,
        transportError: 'لا يوجد مشروع مربوط — اربطه أولًا من شاشة /connect',
      );
    }

    final Stopwatch watch = Stopwatch()..start();
    try {
      final http.Response response = await _http
          .post(
            Uri.parse(endpoint),
            headers: <String, String>{
              'apikey': key,
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(timeout);
      watch.stop();
      return EdgeFunctionCall(
        name: name,
        endpoint: endpoint,
        durationMs: watch.elapsedMilliseconds,
        statusCode: response.statusCode,
        body: response.body,
      );
    } on TimeoutException {
      watch.stop();
      return EdgeFunctionCall(
        name: name,
        endpoint: endpoint,
        durationMs: watch.elapsedMilliseconds,
        transportError: 'انتهت المهلة (${timeout.inSeconds} ثانية)',
      );
    } catch (error) {
      watch.stop();
      return EdgeFunctionCall(
        name: name,
        endpoint: endpoint,
        durationMs: watch.elapsedMilliseconds,
        transportError: '$error',
      );
    }
  }
}
