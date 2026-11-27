import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tawsellni/core/config/project_config_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('reads null until a project is saved', () async {
    expect(await const ProjectConfigStore().read(), isNull);
  });

  test('round-trips the URL and key, trimmed', () async {
    const ProjectConfigStore store = ProjectConfigStore();
    await store.save(
      const ProjectConfig(
        url: ' https://abcdefghijklmnopqrst.supabase.co ',
        anonKey: ' sb_publishable_abcdefghijklmnopqrst ',
      ),
    );

    final ProjectConfig? saved = await store.read();
    expect(saved, isNotNull);
    expect(saved!.url, 'https://abcdefghijklmnopqrst.supabase.co');
    expect(saved.anonKey, 'sb_publishable_abcdefghijklmnopqrst');
    expect(saved.isEmpty, isFalse);
    expect(saved.projectRef, 'abcdefghijklmnopqrst');
  });

  test('clear removes both values', () async {
    const ProjectConfigStore store = ProjectConfigStore();
    await store.save(
      const ProjectConfig(url: 'https://abcdefghij.supabase.co', anonKey: 'sb_publishable_x'),
    );
    await store.clear();
    expect(await store.read(), isNull);
  });

  test('a half-saved project is treated as absent', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      ProjectConfigStore.urlKey: 'https://abcdefghij.supabase.co',
    });
    expect(await const ProjectConfigStore().read(), isNull);
  });
}
