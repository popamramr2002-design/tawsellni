/// The build the running bundle came from.
///
/// `scripts/build_web_pages.sh` writes the short commit and the build time in
/// here, and the home screen prints it at the top, so a screenshot always says
/// which bundle it shows. Without it a capture of a stale service-worker copy
/// is indistinguishable from a capture of the deployed one, which is a whole
/// round of work spent on a screen that is not the screen under discussion.
///
/// A local `flutter run` leaves it at `dev`, which is the honest answer there.
const String kBuildStamp = String.fromEnvironment('BUILD_STAMP', defaultValue: 'dev');
