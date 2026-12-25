/// The request alert, chosen by the platform at compile time.
///
/// Web gets the browser's notification, a beep and a tab-title badge; everything
/// else stays quiet because the OS notification there is FCM's job.
library;

export 'request_alert_base.dart';
export 'request_alert_stub.dart'
    if (dart.library.html) 'request_alert_web.dart'
    show createRequestAlert;
