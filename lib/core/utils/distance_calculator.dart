/// Haversine distance calculator using latlong2.
/// Provides kilometer distance between two LatLng points.
library tawsellni.core.utils.distance_calculator;

import 'package:latlong2/latlong.dart';

/// Returns the distance in kilometers between [a] and [b].
///
/// The raw value is returned on purpose: `Distance()` rounds by default, which
/// turned a 1.4 km route into 1 km and made short legs look like zero progress.
double distanceKm(LatLng a, LatLng b) =>
    Distance(roundResult: false).as(LengthUnit.Kilometer, a, b);
