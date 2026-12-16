import '../domain/entities/ride_models.dart';
import '../domain/ride_pricing.dart';

/// Everything the booking screen has collected when the rider taps «اطلب».
class RideBookingDraft {
  const RideBookingDraft({
    required this.from,
    required this.to,
    this.stops = const <RidePlace>[],
    required this.vehicleKey,
    required this.vehicleLabel,
    required this.paymentMethod,
    required this.quote,
    this.notes,
    this.guestName,
    this.guestPhone,
    this.scheduledAt,
  });

  final RidePlace from;
  final RidePlace to;
  final List<RidePlace> stops;
  final String vehicleKey;
  final String vehicleLabel;
  final String paymentMethod;
  final RideQuote quote;
  final String? notes;

  /// «الحجز لشخص آخر» — the traveller when the booking is not for the account
  /// holder. `null` for a normal booking.
  final String? guestName;
  final String? guestPhone;

  /// «موعد الرحلة» — `null` means the rider wants the ride now.
  final DateTime? scheduledAt;
}

/// Storage boundary of the four Step 6 screens.
///
/// Two implementations exist: [DemoRideRepository] (in memory, used when the
/// app runs without Supabase credentials) and `SupabaseRideRepository` (the
/// tables `requests`, `trips`, `trip_locations`, `messages`).
abstract class RideRepository {
  /// `public.governorates`, ready for the picker.
  Future<List<Governorate>> governorates();

  /// `public.neighborhoods` of one governorate.
  Future<List<Neighborhood>> neighborhoods(String governorateId);

  /// Live ride used by the tracking screen; emits again on every change.
  Stream<Ride?> watchRide(String rideId);

  /// The rider's newest live ride, or `null` when nothing is running.
  Stream<Ride?> watchCurrentRide();

  /// Creates the request and returns the row the app then tracks.
  Future<Ride> requestRide(RideBookingDraft draft);

  Future<void> cancelRide(String rideId, {String? reason});

  /// Raises the SOS flag on the ride.
  Future<void> triggerSos(String rideId);

  Stream<List<RideMessage>> watchMessages(String rideId);

  Future<void> sendMessage(String rideId, String body);

  Future<void> submitRating(String rideId, RideRatingDraft draft);
}
