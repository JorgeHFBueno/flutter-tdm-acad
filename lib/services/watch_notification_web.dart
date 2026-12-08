import 'dart:convert';
import 'dart:js_interop';

import 'watch_notification_service.dart';

/// window.vanguardWatch, defined by web/vanguard_watch.js.
@JS('vanguardWatch')
external _VanguardWatch? get _bridge;

extension type _VanguardWatch(JSObject _) implements JSObject {
  external bool supported();
  external bool enabled();
  external void setEnabled(bool value);
  external bool active();
  external String permission();
  external JSPromise<JSString> requestPermission();
  external void show(String json);
  external void clear(bool all);
  external JSPromise<JSString> drain();
  external void onPending(JSFunction callback);
}

WatchNotifications createWatchNotifications() => _WebWatchNotifications();

class _WebWatchNotifications implements WatchNotifications {
  void Function()? _callback;
  bool _listening = false;

  @override
  bool get supported => _bridge?.supported() ?? false;

  @override
  bool get enabled => _bridge?.enabled() ?? false;

  @override
  set enabled(bool value) => _bridge?.setEnabled(value);

  @override
  String get permission => _bridge?.permission() ?? 'unsupported';

  @override
  bool get active => _bridge?.active() ?? false;

  @override
  Future<String> requestPermission() async {
    final bridge = _bridge;
    if (bridge == null) return 'unsupported';
    return (await bridge.requestPermission().toDart).toDart;
  }

  @override
  void show(String stateJson) => _bridge?.show(stateJson);

  @override
  void clear({bool all = false}) => _bridge?.clear(all);

  @override
  Future<List<Object?>> drainActions() async {
    final bridge = _bridge;
    if (bridge == null) return const [];
    try {
      final raw = (await bridge.drain().toDart).toDart;
      final decoded = jsonDecode(raw);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  @override
  set onActionsPending(void Function()? callback) {
    _callback = callback;
    final bridge = _bridge;
    if (_listening || bridge == null) return;
    _listening = true;
    bridge.onPending((() => _callback?.call()).toJS);
  }
}
