import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Dark mode is optional (light is the brand default) and never blocks the app.
final StateProvider<ThemeMode> themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.light);

/// Accessibility: users can scale text from the profile screen; the value is clamped
/// so layouts keep working at 160%.
final StateProvider<double> textScaleProvider = StateProvider<double>((ref) => 1);
