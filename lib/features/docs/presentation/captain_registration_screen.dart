import 'package:material_ui/material_ui.dart';

import 'onboarding_flow_screen.dart';

/// Comprehensive captain registration: identity, documents, driving licence and
/// vehicle. Wraps the existing onboarding flow under a dedicated name so it can
/// be referenced as the captain registration screen.
class CaptainRegistrationScreen extends StatelessWidget {
  const CaptainRegistrationScreen({super.key});

  @override
  Widget build(BuildContext context) => const OnboardingFlowScreen();
}
