import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async' show unawaited;

import '../../../../core/errors/app_exception.dart';
import '../../../../core/network/supabase_providers.dart';
import '../../../../core/observability/app_logger.dart';
import '../../../../core/services/notification_service.dart';
import '../../data/auth_repository.dart';
import '../../data/guest_preference.dart';
import '../../data/gender_verification_repository.dart';
import '../../domain/entities/app_user.dart';

final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
  );
});

/// Holds the signed-in user (null = signed out) plus one-shot OTP metadata.
class AuthController extends AsyncNotifier<AppUser?> {
  @override
  Future<AppUser?> build() async {
    try {
      final AppUser? user = await ref.read(authRepositoryProvider).restoreSession();
      if (user != null) unawaited(_persistPushToken());
      return user;
    } catch (error, stack) {
      // A failed restore is not "signed out": the stored session may be fine and
      // the network down. The signed-out state is still what the app shows,
      // because the redirect that decides it lives in the router and is not this
      // change's to make; the cause is logged so the two cases can be told apart.
      AppLogger.instance.error('session_restore_failed', error: error, stack: stack);
      return null;
    }
  }

  Future<void> _persistPushToken() async {
    try {
      final String? token = await NotificationService().token();
      if (token == null || token.isEmpty) return;
      await ref.read(authRepositoryProvider).persistPushToken(token);
    } catch (_) {
      // Best-effort: never block auth on token persistence.
    }
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<OtpRequestResult> requestOtp(String phone, OtpChannel channel) {
    return _repo.requestOtp(phone, channel);
  }

  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    required OtpChannel channel,
  }) async {
    final OtpVerifyResult result =
        await _repo.verifyOtp(phone: phone, code: code, channel: channel);
    state = AsyncData<AppUser?>(result.user);
    unawaited(_persistPushToken());
    return result;
  }

  /// Phone number + eight-digit password.
  Future<AppUser> signInWithPassword({
    required String phone,
    required String password,
  }) async {
    final AppUser user = await _repo.signInWithPassword(phone: phone, password: password);
    state = AsyncData<AppUser?>(user);
    unawaited(_persistPushToken());
    return user;
  }

  /// Chooses the account's password; called from the sheet after a verified code.
  Future<void> setPassword(String password) async {
    await _repo.setPassword(password);
  }

  Future<void> selectRole(UserRole role) async {
    final AppUser user = await _repo.selectRole(role);
    state = AsyncData<AppUser?>(user);
  }

  Future<void> selectRoles(List<UserRole> roles) async {
    final AppUser user = await _repo.selectRoles(roles);
    state = AsyncData<AppUser?>(user);
  }

  Future<void> switchActiveRole(UserRole role) async {
    final AppUser user = await _repo.switchActiveRole(role);
    state = AsyncData<AppUser?>(user);
  }

  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final AppUser user = await _repo.signInWithEmail(email: email, password: password);
    state = AsyncData<AppUser?>(user);
    unawaited(_persistPushToken());
    return user;
  }

  /// Creates an email + password account. Returns null when the project
  /// requires the user to confirm the email before a session exists.
  Future<AppUser?> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final AppUser? user =
        await _repo.signUpWithEmail(email: email, password: password);
    if (user != null) state = AsyncData<AppUser?>(user);
    return user;
  }

  Future<void> resetPasswordForEmail(String email) async {
    await _repo.resetPasswordForEmail(email);
  }

  Future<void> changePassword(String newPassword) async {
    await _repo.changePassword(newPassword);
  }

  Future<void> changeEmail(String newEmail) async {
    await _repo.changeEmail(newEmail);
  }

  Future<void> updateProfile({
    String? name,
    String? nationality,
    DateTime? birthDate,
    String? photoUrl,
    String? gender,
  }) async {
    final AppUser user = await _repo.updateProfile(
      name: name,
      nationality: nationality,
      birthDate: birthDate,
      photoUrl: photoUrl,
      gender: gender,
    );
    state = AsyncData<AppUser?>(user);
  }

  /// Reloads the profile after a verification RPC changed `users`.
  Future<void> refreshProfile() async {
    final AppUser? user = await _repo.refreshProfile();
    if (user != null) state = AsyncData<AppUser?>(user);
  }

  Future<void> signOut() async {
    await _repo.signOut();
    state = const AsyncData<AppUser?>(null);
  }

  /// Deletes the signed-in account (0048) and returns the app to signed-out.
  Future<void> deleteAccount({String? reason}) async {
    await _repo.deleteAccount(reason: reason);
    state = const AsyncData<AppUser?>(null);
  }
}

final AsyncNotifierProvider<AuthController, AppUser?> authControllerProvider =
    AsyncNotifierProvider<AuthController, AppUser?>(AuthController.new);

/// Whether the app offers the code as a way in.
///
/// The admin panel owns the answer (`app_settings.otp_login_enabled`) and
/// `request-otp` enforces it; this provider is how the login screen knows which
/// of the two ways in to draw. While it is loading the screen assumes **true**,
/// which is the state it was in before the switch existed.
final FutureProvider<bool> otpLoginEnabledProvider = FutureProvider<bool>((ref) {
  return ref.watch(authRepositoryProvider).otpLoginEnabled();
});

/// Synchronous convenience view of the signed-in user.
final Provider<AppUser?> currentUserProvider = Provider<AppUser?>((ref) {
  return ref.watch(authControllerProvider).valueOrNull;
});

/// True only when the auth read has finished and there is nobody signed in.
///
/// A screen behind an account reads this before it runs its queries: signed
/// out, the query is not the thing that failed, and a retry button cannot fix
/// it. While the first read is still in flight this stays false, so the screen
/// shows its skeleton rather than a sign-in wall it may have to take back.
final Provider<bool> signedOutProvider = Provider<bool>((ref) {
  final AsyncValue<AppUser?> auth = ref.watch(authControllerProvider);
  if (auth.isLoading && !auth.hasValue) return false;
  return auth.valueOrNull == null;
});

final Provider<GenderVerificationRepository> genderVerificationRepositoryProvider =
    Provider<GenderVerificationRepository>((ref) {
  return GenderVerificationRepository(
    client: ref.watch(supabaseClientProvider),
    demo: ref.watch(demoModeProvider),
    userId: ref.watch(currentUserProvider)?.id,
  );
});


/// Minimal "continue as guest" state: no account, but the rider can still
/// book a ride that is persisted with `rider_id = null`.
class GuestInfo {
  const GuestInfo({required this.name, required this.phone});
  final String name;
  final String phone;
}

/// Seeded from [GuestPreference], which `main` loads before the first frame, so a
/// reload keeps her a guest instead of sending her back to the login screen.
final StateProvider<bool> guestModeProvider =
    StateProvider<bool>((ref) => GuestPreference.active);

final StateProvider<GuestInfo?> guestInfoProvider = StateProvider<GuestInfo?>(
  (ref) => GuestPreference.active
      ? GuestInfo(name: GuestPreference.name, phone: GuestPreference.phone)
      : null,
);

final Provider<bool> isCaptainProvider = Provider<bool>((ref) {
  return ref.watch(currentUserProvider)?.role == UserRole.captain;
});

final Provider<bool> isArtisanProvider = Provider<bool>((ref) {
  return ref.watch(currentUserProvider)?.role == UserRole.artisan;
});

final Provider<bool> isGuardianProvider = Provider<bool>((ref) {
  return ref.watch(currentUserProvider)?.role == UserRole.guardian;
});

final Provider<bool> isDeliveryAgentProvider = Provider<bool>((ref) {
  return ref.watch(currentUserProvider)?.role == UserRole.deliveryAgent;
});


/// Rebuilds screens when authentication fails with an expired session.
String describeError(Object error) => AppErrors.message(error);
