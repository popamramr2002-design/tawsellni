import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/config/app_config.dart';
import '../../../core/demo/demo_store.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/json_utils.dart';
import '../domain/entities/app_user.dart';

class OtpRequestResult {
  const OtpRequestResult({
    required this.channel,
    this.resendAfter = AppConfig.otpResendSeconds,
    this.debugCode,
    this.manual = false,
  });

  final OtpChannel channel;
  final int resendAfter;

  /// Populated only by the backend when OTP_DEBUG=true (development projects).
  final String? debugCode;

  /// True when the backend kept the request instead of sending it
  /// (`app_settings.manual_otp_enabled`): the owner reads the code in the
  /// dashboard and sends it over WhatsApp himself. No provider was called, so
  /// the app must confirm the request instead of saying «تم الإرسال».
  final bool manual;
}

/// What a verified code gives back: the signed-in user, and whether the account
/// has ever chosen a password.
///
/// `passwordSet` is what the OTP screen asks before offering the set-password
/// sheet. It is the server's answer (`users.password_set_at`), not a guess from
/// the client: an account that has never chosen one still signs in with a code.
class OtpVerifyResult {
  const OtpVerifyResult({required this.user, required this.passwordSet});

  final AppUser user;
  final bool passwordSet;
}

/// Phone authentication, two ways in.
///
/// The code path: the `request-otp` / `verify-otp` Edge Functions deliver a
/// six-digit code over WhatsApp (SMS fallback) and exchange it for a real
/// Supabase session. No provider key ever reaches the device.
///
/// The password path: `login-with-password` maps the number to the account it
/// belongs to and checks the password against Supabase Auth, behind a lockout
/// that the app cannot lift. Supabase has no phone+password grant, so the account
/// is an Auth user whose email is the number at `phone.tawsellni.app`; the
/// password is that account's password, hashed by Supabase. Nothing about a
/// password is stored by this app.
class AuthRepository {
  AuthRepository({required sb.SupabaseClient? client, required bool demo})
      : _client = client,
        _demo = demo;

  final sb.SupabaseClient? _client;
  final bool _demo;

  /// Explicit column list (DEBT-042) — shared const per table.
  static const String _userColumns =
      'id, phone, role, name, photo_url, nationality, birth_date, gender, gender_verified, '
      'rating, ratings_count, status, last_otp_channel, role_selected';

  /// The demo account, in one place.
  ///
  /// Demo mode has no server, so the code path and the password path both sign in
  /// as the same fake rider. It used to be spelled out in each path, which is how
  /// the name ended up written twice and the demo drifted.
  static AppUser _demoUser({String phone = '', String email = ''}) {
    return AppUser(
      id: DemoStore.riderId,
      phone: phone,
      email: email.isEmpty ? null : email,
      name: 'أحمد محمود',
      rating: 4.9,
      ratingsCount: 34,
      roleSelected: true,
    );
  }

  sb.SupabaseClient get _requireClient {
    final sb.SupabaseClient? client = _client;
    if (client == null) throw AppException.unauthorized();
    return client;
  }

  /// Restores the session saved by supabase_flutter on device start.
  Future<AppUser?> restoreSession() async {
    if (_demo) return DemoStore.instance.sessionUser;
    final sb.SupabaseClient client = _requireClient;
    final sb.Session? session = client.auth.currentSession;
    if (session == null) return null;
    return _loadProfile(session.user.id, session.user.phone ?? '', email: session.user.email);
  }

  Future<OtpRequestResult> requestOtp(String phone, OtpChannel channel) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return OtpRequestResult(channel: channel, debugCode: '1234');
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.FunctionResponse response = await client.functions.invoke(
        'request-otp',
        body: <String, dynamic>{'phone': phone, 'channel': channel.apiValue},
      );
      final Map<String, dynamic> data = Json.map(response.data);
      if (response.status != 200) {
        throw _statusError(response.status, data, fallbackCode: 'delivery_failed');
      }
      return OtpRequestResult(
        channel: channel,
        resendAfter: Json.integer(data['resend_after'], AppConfig.otpResendSeconds),
        debugCode: Json.strOrNull(data['debug_code']),
        // `delivery: 'manual'` is the explicit signal; `status:
        // 'request_received'` is the same answer spelled the way the function
        // documents it, so an older build still reads it correctly.
        manual: Json.str(data['delivery']) == 'manual' ||
            Json.str(data['status']) == 'request_received',
      );
    } on sb.FunctionException catch (error) {
      throw _functionError(error, fallbackCode: 'delivery_failed');
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  /// Whether the app offers the code path at all.
  ///
  /// Read from `app_settings.otp_login_enabled` — a public row, so the login
  /// screen can read it before anybody is signed in. A missing row or a failed
  /// read answers **true**: the code is how everybody signs in today, and a
  /// hiccup must not hide the way in. When it is genuinely off, `request-otp`
  /// refuses the request anyway, so the screen and the server cannot disagree for
  /// longer than one tap.
  Future<bool> otpLoginEnabled() async {
    if (_demo) return true;
    final sb.SupabaseClient? client = _client;
    if (client == null) return true;
    try {
      final Map<String, dynamic>? row = await client
          .from('app_settings')
          .select('value')
          .eq('key', 'otp_login_enabled')
          .maybeSingle();
      if (row == null) return true;
      final Object? value = row['value'];
      if (value is bool) return value;
      if (value is Map && value['enabled'] is bool) return value['enabled'] as bool;
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    required OtpChannel channel,
  }) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (code != '123456') {
        throw AppException(
          AppErrors.sentenceFor('demo_invalid_code'),
          code: 'invalid_code',
        );
      }
      final AppUser user = (DemoStore.instance.sessionUser ?? _demoUser(phone: phone))
          .copyWith(lastOtpChannel: channel.apiValue);
      DemoStore.instance.sessionUser = user;
      // The demo account has never chosen a password, so the set-password sheet
      // is part of what the demo shows.
      return OtpVerifyResult(user: user, passwordSet: false);
    }

    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.FunctionResponse response = await client.functions.invoke(
        'verify-otp',
        body: <String, dynamic>{'phone': phone, 'code': code, 'channel': channel.apiValue},
      );
      final Map<String, dynamic> data = Json.map(response.data);
      if (response.status != 200) {
        throw _statusError(response.status, data, fallbackCode: 'invalid_code');
      }
      final Map<String, dynamic> session = Json.map(data['session']);
      final String accessToken = Json.str(session['access_token']);
      final String refreshToken = Json.str(session['refresh_token']);
      if (accessToken.isEmpty) throw AppException.unauthorized();

      await client.auth.setSession(refreshToken, accessToken: accessToken);
      final Map<String, dynamic> userMap = Json.map(data['user']);
      final String id = Json.str(userMap['id']);
      final AppUser user = await _loadProfile(id, phone);
      await client.from('users').update(<String, dynamic>{
        'last_otp_channel': channel.apiValue,
      }).eq('id', id);
      return OtpVerifyResult(
        user: user.copyWith(lastOtpChannel: channel.apiValue),
        passwordSet: Json.boolean(userMap['password_set']),
      );
    } on sb.FunctionException catch (error) {
      throw _attemptError(error, fallbackCode: 'invalid_code');
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  /// Signs in with the phone number and the eight-digit password.
  ///
  /// The session is Supabase's own: the function returns the tokens it minted
  /// after `signInWithPassword` succeeded, and the app stores them exactly as it
  /// stores the ones a verified code returns.
  Future<AppUser> signInWithPassword({
    required String phone,
    required String password,
  }) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (password != '12345678') {
        throw AppException(
          AppErrors.sentenceFor('demo_invalid_password'),
          code: 'invalid_credentials',
          attemptsLeft: 4,
        );
      }
      final AppUser user = DemoStore.instance.sessionUser ?? _demoUser(phone: phone);
      DemoStore.instance.sessionUser = user;
      return user;
    }

    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.FunctionResponse response = await client.functions.invoke(
        'login-with-password',
        body: <String, dynamic>{'phone': phone, 'password': password},
      );
      final Map<String, dynamic> data = Json.map(response.data);
      if (response.status != 200) {
        throw _statusError(response.status, data, fallbackCode: 'invalid_credentials');
      }

      final Map<String, dynamic> session = Json.map(data['session']);
      final String accessToken = Json.str(session['access_token']);
      final String refreshToken = Json.str(session['refresh_token']);
      if (accessToken.isEmpty) throw AppException.unauthorized();

      await client.auth.setSession(refreshToken, accessToken: accessToken);
      final Map<String, dynamic> userMap = Json.map(data['user']);
      final String id = Json.str(userMap['id']);
      if (id.isEmpty) throw AppException.unauthorized();
      return _loadProfile(id, phone);
    } on sb.FunctionException catch (error) {
      throw _attemptError(error, fallbackCode: 'invalid_credentials');
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  /// Chooses the password the account signs in with from now on.
  ///
  /// Needs a session: it is called from the sheet that follows a verified code,
  /// which is the moment the person has proved they hold the number. The password
  /// is handed to Supabase Auth and stored hashed there — never in a table of
  /// ours, and never in this process.
  Future<void> setPassword(String password) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.FunctionResponse response = await client.functions.invoke(
        'set-password',
        body: <String, dynamic>{'password': password},
      );
      if (response.status != 200) {
        throw _statusError(
          response.status,
          Json.map(response.data),
          fallbackCode: 'password_update_failed',
        );
      }
    } on sb.FunctionException catch (error) {
      throw _attemptError(error, fallbackCode: 'password_update_failed');
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException.network(error);
    }
  }

  Future<AppUser> selectRole(UserRole role) async {
    return selectRoles(<UserRole>[role]);
  }

  /// Select one or more roles. Creates profile rows and activation requests.
  Future<AppUser> selectRoles(List<UserRole> roles) async {
    final AppUser? current = await restoreSession();
    if (current == null) throw AppException.unauthorized();
    if (_demo) {
      final UserRole active = roles.isNotEmpty ? roles.first : UserRole.rider;
      final AppUser updated = current.copyWith(role: active, roles: roles, roleSelected: true);
      DemoStore.instance.sessionUser = updated;
      return updated;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      final UserRole active = roles.isNotEmpty ? roles.first : UserRole.rider;
      await client
          .from('users')
          .update(<String, dynamic>{'role': active.apiValue, 'role_selected': true}).eq('id', current.id);

      // `activate_role` inserts a pending row only when the role is new, so an
      // already approved role is never downgraded back to pending.
      for (final UserRole r in roles) {
        await client.rpc('activate_role', params: <String, dynamic>{
          'p_role': r.apiValue,
        });
      }

      return current.copyWith(role: active, roles: roles, roleSelected: true);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حفظ نوع الحساب.');
    }
  }

  /// Switch the active role (must be approved).
  Future<AppUser> switchActiveRole(UserRole role) async {
    final AppUser? current = await restoreSession();
    if (current == null) throw AppException.unauthorized();
    if (_demo) {
      final AppUser updated = current.copyWith(role: role);
      DemoStore.instance.sessionUser = updated;
      return updated;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      await client.rpc('switch_active_role', params: <String, dynamic>{
        'p_role': role.apiValue,
      });
      // Re-read the profile so `role` and the approved `roles` list stay in sync.
      final AppUser refreshed = await restoreSession() ?? current;
      return refreshed.copyWith(role: role);
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تغيير الدور.');
    }
  }

  /// Fetch the user's approved roles.
  Future<List<UserRole>> fetchMyRoles() async {
    if (_demo) return <UserRole>[UserRole.rider];
    final sb.SupabaseClient client = _requireClient;
    try {
      final List<dynamic> rows = await client
          .from('user_roles')
          .select('role')
          .eq('user_id', client.auth.currentUser!.id)
          .eq('status', 'approved');
      return rows
          .map((r) => enumByName(UserRole.values, (r as Map<String, dynamic>)['role'], UserRole.rider))
          .toList();
    } catch (error) {
      return <UserRole>[];
    }
  }

  /// Sign in with email and password (Supabase Auth).
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final AppUser user = AppUser(
        id: DemoStore.riderId,
        phone: '',
        email: email.trim(),
        name: 'مستخدم تجريبي',
        rating: 4.9,
        ratingsCount: 34,
        roleSelected: true,
      );
      DemoStore.instance.sessionUser = user;
      return user;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.AuthResponse response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final sb.User? authUser = response.user;
      if (authUser == null) throw AppException.unauthorized();
      final AppUser user =
          await _loadProfile(authUser.id, authUser.phone ?? '', email: authUser.email);
      return user;
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تسجيل الدخول. تحقّق من البريد وكلمة المرور.');
    }
  }

  /// Creates a new email + password account (Supabase Auth).
  ///
  /// Returns the new profile when a session is issued right away. Returns null
  /// when the project requires email confirmation first; the caller then asks
  /// the user to confirm and sign in.
  Future<AppUser?> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      // Email confirmation is required before the first session, mirroring the
      // secure production flow. The demo user signs in afterwards.
      return null;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      final sb.AuthResponse response = await client.auth.signUp(
        email: email.trim(),
        password: password,
      );
      final sb.User? authUser = response.user;
      if (authUser == null) throw AppException.unauthorized();
      // Supabase hides existing emails by returning a user with no identities.
      final bool alreadyRegistered =
          response.session == null && (authUser.identities?.isEmpty ?? false);
      if (alreadyRegistered) {
        throw const AppException('email_exists', code: 'email_exists');
      }
      if (response.session == null) return null;
      return await _loadProfile(authUser.id, authUser.phone ?? '', email: authUser.email);
    } on AppException {
      rethrow;
    } on sb.AuthException catch (error) {
      throw _authError(error);
    } catch (error, stack) {
      // Keep the cause: the sentence names what failed instead of a
      // bare «تعذّر تنفيذ الطلب من الخادم» that could describe anything.
      throw AppException.from(error, stack: stack);
    }
  }

  /// Maps a Supabase Auth failure to a known code the UI can localise.
  static AppException _authError(sb.AuthException error) {
    final String raw = error.message.toLowerCase();
    if (raw.contains('already registered') || raw.contains('already exists')) {
      return AppException('email_exists', code: 'email_exists', cause: error);
    }
    if (raw.contains('invalid email') || raw.contains('validate email')) {
      return AppException('email_invalid', code: 'email_invalid', cause: error);
    }
    if (raw.contains('password')) {
      return AppException('weak_password', code: 'weak_password', cause: error);
    }
    if (raw.contains('signups not allowed') || raw.contains('signup is disabled')) {
      return AppException('signup_disabled', code: 'signup_disabled', cause: error);
    }
    if (raw.contains('rate limit')) {
      return AppException('rate_limited', code: 'rate_limited', cause: error);
    }
    return AppException.backend(error);
  }

  /// Send password reset email.
  Future<void> resetPasswordForEmail(String email) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      await client.auth.resetPasswordForEmail(email.trim());
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر إرسال رابط الاستعادة.');
    }
  }

  /// Change the current user's password (requires a signed-in session).
  Future<void> changePassword(String newPassword) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      await client.auth.updateUser(sb.UserAttributes(password: newPassword));
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تغيير كلمة المرور.');
    }
  }

  /// Change the current user's email (requires a signed-in session).
  Future<void> changeEmail(String newEmail) async {
    if (_demo) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      return;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      await client.auth.updateUser(sb.UserAttributes(email: newEmail.trim()));
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تغيير البريد الإلكتروني.');
    }
  }

  Future<AppUser> updateProfile({
    String? name,
    String? nationality,
    DateTime? birthDate,
    String? photoUrl,
    String? pushToken,
    String? gender,
  }) async {
    final AppUser? current = await restoreSession();
    if (current == null) throw AppException.unauthorized();
    final AppUser updated = current.copyWith(
      name: name ?? current.name,
      nationality: nationality ?? current.nationality,
      birthDate: birthDate ?? current.birthDate,
      photoUrl: photoUrl ?? current.photoUrl,
      gender: gender ?? current.gender,
    );
    if (_demo) {
      DemoStore.instance.sessionUser = updated;
      return updated;
    }
    final sb.SupabaseClient client = _requireClient;
    try {
      await client.from('users').update(<String, dynamic>{
        'name': updated.name,
        'nationality': updated.nationality,
        'birth_date': updated.birthDate?.toIso8601String().split('T').first,
        'photo_url': updated.photoUrl,
        if (gender != null) 'gender': gender,
        if (pushToken != null) 'push_token': pushToken,
      }).eq('id', current.id);
      return updated;
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر تحديث البيانات.');
    }
  }

  /// Re-reads the signed-in profile (after a verification call changed it).
  Future<AppUser?> refreshProfile() async {
    if (_demo) return DemoStore.instance.sessionUser;
    final sb.SupabaseClient client = _requireClient;
    final sb.Session? session = client.auth.currentSession;
    if (session == null) return null;
    return _loadProfile(session.user.id, session.user.phone ?? '', email: session.user.email);
  }

  Future<void> persistPushToken(String token) async {
    if (_demo || token.isEmpty) return;
    try {
      await _requireClient.from('users').update(<String, dynamic>{'push_token': token}).eq(
            'id',
            _requireClient.auth.currentUser?.id ?? '',
          );
    } catch (_) {
      // Token refresh is best-effort; a failure must never block the UI.
    }
  }

  Future<void> signOut() async {
    if (_demo) {
      DemoStore.instance.sessionUser = null;
      return;
    }
    await _client?.auth.signOut();
  }

  /// GDPR deletion (0048). `delete_my_account()` takes no user id, so the RPC
  /// can only ever delete its caller: it marks the account, cancels live rides,
  /// drops the 2FA factor, deletes every auth session and bans the auth user.
  /// The local session is dropped afterwards so the app returns to login.
  Future<void> deleteAccount({String? reason}) async {
    if (_demo) {
      DemoStore.instance.sessionUser = null;
      return;
    }
    try {
      await _requireClient.rpc('delete_my_account', params: <String, dynamic>{
        if (reason != null && reason.trim().isNotEmpty) 'p_reason': reason.trim(),
      });
    } catch (error) {
      throw AppException.backend(error, message: 'تعذّر حذف الحساب. حاول مرة أخرى.');
    }
    try {
      // The server already deleted the sessions; this clears the local one.
      await _client?.auth.signOut();
    } catch (_) {
      // A banned user cannot sign out over the network; the local state is what
      // matters, and the controller clears it.
    }
  }

  Future<AppUser> _loadProfile(String id, String phone, {String? email}) async {
    final sb.SupabaseClient client = _requireClient;
    final Map<String, dynamic>? row =
        await client.from('users').select(_userColumns).eq('id', id).maybeSingle();
    AppUser user;
    if (row != null) {
      user = AppUser.fromMap(row).copyWith(email: email);
    } else {
      // First sign-in: create the profile row (RLS allows inserting only your own id).
      // Wallets are written by server-side RPCs only (no client INSERT policy),
      // so creating one here would fail the whole sign-in.
      final Map<String, dynamic> payload = <String, dynamic>{
        'id': id,
        'phone': phone.isEmpty ? null : phone,
        'role': 'rider',
        'role_selected': false,
      };
      final Map<String, dynamic> created = await client
          .from('users')
          .insert(payload)
          .select(_userColumns)
          .single();
      user = AppUser.fromMap(created).copyWith(email: email);
    }

    // Load every role the user holds (pending, approved or suspended) so the
    // activation gate keeps showing pending/rejected roles after a refresh.
    // The active role from `users` is always included and listed first.
    try {
      final List<dynamic> roleRows = await client
          .from('user_roles')
          .select('role, status')
          .eq('user_id', id);
      final List<UserRole> heldRoles = roleRows
          .map((dynamic r) => enumByName(
              UserRole.values,
              (r as Map<String, dynamic>)['role'],
              UserRole.rider))
          .toList();
      final List<UserRole> roles = <UserRole>[user.role];
      for (final UserRole r in heldRoles) {
        if (!roles.contains(r)) roles.add(r);
      }
      user = user.copyWith(roles: roles);
    } catch (_) {
      // user_roles table may not exist yet (demo mode / pre-migration); keep
      // the role from the users table.
    }
    return user;
  }

  /// What each status means for the OTP functions — one short table.
  ///
  /// `AppErrors.message` swaps a known code (e.g. `delivery_failed`) for the
  /// generic sentence, so these rows carry `function_<status>` codes that pass
  /// through untouched and keep the actionable text on screen.
  static const Map<int, String> functionStatusMessages = <int, String>{
    0: 'لم يصل الطلب إلى الخادم — تحقّق من الشبكة والرابط.',
    401: 'الدالة رفضت الطلب — أطفئ «Verify JWT» لهذه الدالة في لوحة Supabase.',
    403: 'الدالة رفضت الطلب — أطفئ «Verify JWT» لهذه الدالة في لوحة Supabase.',
    404: 'الدالة غير منشورة على المشروع (404).',
    429: 'طلبات كثيرة — انتظر قليلًا ثم أعد المحاولة.',
    502: 'لا يوجد مزوّد رسائل مضبوط — فعّل OTP_DEBUG أو أضف مفاتيح المزوّد.',
  };

  /// Turns a function failure into an Arabic message that names the real cause.
  ///
  /// Every non-2xx used to be reported as the fallback code, so a 401 (gateway
  /// refusing a publishable key), a 404 (function never deployed) and a 502 (no
  /// messaging provider configured) all read as the same «تعذّر إرسال الكود».
  static AppException _functionError(
    sb.FunctionException error, {
    required String fallbackCode,
  }) {
    final String? statusMessage = functionStatusMessages[error.status];
    if (statusMessage != null) {
      return AppException(statusMessage, code: 'function_${error.status}', cause: error);
    }

    final String code = _detailsCode(error.details);
    final String? known = AppErrors.known(code);
    if (known != null) return AppException(known, code: code, cause: error);
    if (error.status >= 500) {
      return AppException(
        'خطأ في الخادم (${error.status}) — راجع سجلّ الدالة في اللوحة.',
        code: 'function_server',
        cause: error,
      );
    }
    return AppException('تعذّر تنفيذ الطلب (${error.status}).', code: fallbackCode, cause: error);
  }

  /// The same table, for the case where a non-2xx answer arrives as a value
  /// instead of an exception (`invoke` normally throws `FunctionException`).
  static AppException _statusError(
    int status,
    Map<String, dynamic> body, {
    required String fallbackCode,
  }) {
    final String code = _detailsCode(body);
    final AppException? attempt = _attemptFrom(code, body);
    if (attempt != null) return attempt;
    final String? known = AppErrors.known(code);
    if (known != null) return AppException(known, code: code, cause: body);
    return AppException(
      functionStatusMessages[status] ?? 'تعذّر تنفيذ الطلب ($status).',
      code: 'function_$status',
      cause: body,
    );
  }

  /// A refusal that carries *how long* or *how many tries are left*.
  ///
  /// The screen can only say «جرّب تاني بعد ١٥ دقيقة» if the number travels with
  /// the failure. It comes from the server's own clock — a wait invented on the
  /// device would be a guess about somebody's lockout.
  static AppException? _attemptFrom(String code, Map<String, dynamic> body) {
    if (code != 'too_many_attempts') return null;
    final int retry = Json.integer(body['retry_after'], 0);
    final int left = Json.integer(body['attempts_left'], -1);
    return AppException(
      AppErrors.sentenceFor(code),
      code: code,
      retryAfterSeconds: retry > 0 ? retry : null,
      attemptsLeft: left >= 0 ? left : null,
      cause: body,
    );
  }

  /// [FunctionException] → the sentence the person should read.
  ///
  /// `FunctionException.details` is the decoded body for a function that answers
  /// JSON, which is how the attempt counters come back.
  static AppException _attemptError(
    sb.FunctionException error, {
    required String fallbackCode,
  }) {
    final Map<String, dynamic> body = Json.map(error.details);
    final String code = _detailsCode(body).isNotEmpty ? _detailsCode(body) : _detailsCode(error.details);
    final AppException? attempt = _attemptFrom(code, body);
    if (attempt != null) return attempt;
    return _functionError(error, fallbackCode: fallbackCode);
  }

  /// The `error` code carried by a function response body, or `''`.
  ///
  /// `details` is usually the decoded JSON map and occasionally a plain string.
  static String _detailsCode(Object? details) {
    final String direct = Json.str(Json.map(details)['error']);
    if (direct.isNotEmpty) return direct;
    final String raw = details?.toString() ?? '';
    for (final String known in AppErrors.codes) {
      if (raw.contains(known)) return known;
    }
    return '';
  }
}
