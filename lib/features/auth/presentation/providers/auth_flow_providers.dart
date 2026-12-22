import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/app_user.dart';

class PendingOtp {
  const PendingOtp({required this.phone, required this.channel, this.debugCode, this.manual = false});

  /// Local format: 01012345678 (11 digits).
  final String phone;
  final OtpChannel channel;
  final String? debugCode;

  /// The request is waiting for the owner to send the code by hand (manual
  /// mode). The OTP screen then confirms the request instead of announcing a
  /// delivery, and hides the SMS channel switch — there is nothing to switch.
  final bool manual;
}

final StateProvider<PendingOtp?> pendingOtpProvider = StateProvider<PendingOtp?>((ref) => null);

/// Remembers the last delivery channel so the sheet opens on the user's preference.
class OtpPreferences {
  const OtpPreferences();

  static const String _key = 'otp_channel';

  Future<OtpChannel> lastChannel() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key) == 'sms' ? OtpChannel.sms : OtpChannel.whatsapp;
  }

  Future<void> save(OtpChannel channel) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, channel.name);
  }
}

final Provider<OtpPreferences> otpPreferencesProvider = Provider<OtpPreferences>((ref) {
  return const OtpPreferences();
});
