import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'app_update_source.dart';

@JS('vanguardBuild')
external JSString? get _vanguardBuild;

AppUpdateSource createAppUpdateSource() => _WebUpdateSource();

class _WebUpdateSource implements AppUpdateSource {
  @override
  bool get supported => true;

  @override
  String? runningBuild() => _vanguardBuild?.toDart;

  @override
  Future<String?> deployedBuild() async {
    try {
      // Query string keeps the service worker and the browser cache out.
      final url = 'flutter_bootstrap.js?t=${DateTime.now().millisecondsSinceEpoch}';
      final response = await web.window
          .fetch(url.toJS, web.RequestInit(cache: 'no-store'))
          .toDart;
      if (!response.ok) return null;
      final text = await response.text().toDart;
      return parseVanguardBuild(text.toDart);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> reloadToLatest() async {
    try {
      final registrations =
          await web.window.navigator.serviceWorker.getRegistrations().toDart;
      for (final registration in registrations.toDart) {
        final script = registration.active?.scriptURL ?? '';
        // The push worker (firebase-messaging-sw.js) stays registered.
        if (script.contains('flutter_service_worker')) {
          await registration.unregister().toDart;
        }
      }
      final keys = await web.window.caches.keys().toDart;
      for (final key in keys.toDart) {
        if (key.toDart.startsWith('flutter')) {
          await web.window.caches.delete(key.toDart).toDart;
        }
      }
    } catch (_) {
      // A plain reload still picks up the new build in most cases.
    }
    web.window.location.reload();
  }
}
