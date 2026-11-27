import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tawsellni/features/setup/data/project_probe.dart';
import 'package:tawsellni/features/setup/domain/project_credentials.dart';

const ProjectCredentials _credentials = ProjectCredentials(
  url: 'https://abcdefghijklmnopqrst.supabase.co',
  anonKey: 'sb_publishable_abcdefghijklmnopqrst',
);

void main() {
  test('200 with rows → ok and a service count', () async {
    late http.Request seen;
    final ProjectProbe probe = ProjectProbe(
      httpClient: MockClient((http.Request request) async {
        seen = request;
        return http.Response('[{"id":"1"},{"id":"2"},{"id":"3"}]', 200);
      }),
    );

    final ProbeResult result = await probe.check(_credentials);

    expect(result.status, ProbeStatus.ok);
    expect(result.serviceCount, 3);
    expect(result.isSuccess, isTrue);
    expect(seen.url.path, '/rest/v1/services');
    expect(seen.url.queryParameters['select'], 'id');
    expect(seen.headers['apikey'], _credentials.anonKey);
    expect(seen.headers['Authorization'], 'Bearer ${_credentials.anonKey}');
  });

  test('200 with an empty catalogue still counts as reachable, with a seed hint', () async {
    final ProbeResult result = await ProjectProbe(
      httpClient: MockClient((_) async => http.Response('[]', 200)),
    ).check(_credentials);

    expect(result.status, ProbeStatus.ok);
    expect(result.serviceCount, 0);
    expect(result.message, contains('فارغ'));
  });

  test('401 → unauthorized', () async {
    final ProbeResult result = await ProjectProbe(
      httpClient: MockClient((_) async => http.Response('{"message":"Invalid API key"}', 401)),
    ).check(_credentials);

    expect(result.status, ProbeStatus.unauthorized);
    expect(result.reachable, isFalse);
    expect(result.message, contains('401'));
  });

  test('404 + 42P01 → schemaMissing (key is fine, migrations are not)', () async {
    final ProbeResult result = await ProjectProbe(
      httpClient: MockClient(
        (_) async => http.Response(
          '{"code":"42P01","message":"relation \\"public.services\\" does not exist"}',
          404,
        ),
      ),
    ).check(_credentials);

    expect(result.status, ProbeStatus.schemaMissing);
    expect(result.reachable, isTrue);
    expect(result.message, contains('db push'));
  });

  test('500 → serverError', () async {
    final ProbeResult result = await ProjectProbe(
      httpClient: MockClient((_) async => http.Response('boom', 500)),
    ).check(_credentials);

    expect(result.status, ProbeStatus.serverError);
    expect(result.statusCode, 500);
  });

  test('a thrown client error → unreachable', () async {
    final ProbeResult result = await ProjectProbe(
      httpClient: MockClient((_) async => throw Exception('dns failure')),
    ).check(_credentials);

    expect(result.status, ProbeStatus.unreachable);
    expect(result.reachable, isFalse);
  });

  test('a slow response hits the timeout', () async {
    final ProbeResult result = await ProjectProbe(
      timeout: const Duration(milliseconds: 10),
      httpClient: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        return http.Response('[]', 200);
      }),
    ).check(_credentials);

    expect(result.status, ProbeStatus.unreachable);
    expect(result.message, contains('المهلة'));
  });
}
