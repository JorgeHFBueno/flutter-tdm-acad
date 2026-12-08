import 'watch_notification_stub.dart'
    if (dart.library.js_interop) 'watch_notification_web.dart' as platform;

/// Phone notification for the exercise in progress, mirrored on the watch
/// (web/vanguard_watch.js). Opt-in per device; off where unsupported.
abstract class WatchNotifications {
  /// Browser can show it (service worker + notifications).
  bool get supported;

  /// Turned on in Settings on this device.
  bool get enabled;
  set enabled(bool value);

  /// 'granted', 'denied', 'default' or 'unsupported'.
  String get permission;

  /// Supported, enabled and allowed: notifications are shown.
  bool get active;

  Future<String> requestPermission();

  /// Shows (or updates) the notification from a WatchExerciseState JSON.
  void show(String stateJson);

  /// Removes the exercise notification; [all] also the "concluído" one.
  void clear({bool all = false});

  /// Buttons tapped since the last call (raw JSON items), oldest first.
  Future<List<Object?>> drainActions();

  /// Called when taps may be waiting (tap broadcast, app visible again).
  set onActionsPending(void Function()? callback);
}

final WatchNotifications watchNotifications = platform.createWatchNotifications();
