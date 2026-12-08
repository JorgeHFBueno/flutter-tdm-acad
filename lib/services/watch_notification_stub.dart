import 'watch_notification_service.dart';

WatchNotifications createWatchNotifications() => _NoWatchNotifications();

class _NoWatchNotifications implements WatchNotifications {
  @override
  bool get supported => false;

  @override
  bool get enabled => false;

  @override
  set enabled(bool value) {}

  @override
  String get permission => 'unsupported';

  @override
  bool get active => false;

  @override
  Future<String> requestPermission() async => 'unsupported';

  @override
  void show(String stateJson) {}

  @override
  void clear({bool all = false}) {}

  @override
  Future<List<Object?>> drainActions() async => const [];

  @override
  set onActionsPending(void Function()? callback) {}
}
