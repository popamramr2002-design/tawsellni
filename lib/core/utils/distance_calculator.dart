/// Haversine distance calculator using latlong2.
/// Provides kilometer distance between two LatLng points.
library tawsellni.core.utils.distance_calculator;

import 'package:latlong2/latlong.dart';

/// Returns the distance in kilometers between [a] and [b].
double distanceKm(LatLng a, LatLng b) =>
    Distance().as(LengthUnit.Kilometer, a, b);