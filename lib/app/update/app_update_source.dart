import 'app_update_source_stub.dart'
    if (dart.library.js_interop) 'app_update_source_web.dart' as platform;

/// Where the running and the deployed build ids come from. Only the web
/// build has them; elsewhere [supported] is false and nothing is checked.
abstract class AppUpdateSource {
  bool get supported;

  /// Id of the build running now, or null when unknown (debug runs).
  String? runningBuild();

  /// Id of the build currently deployed, or null when it can't be read.
  Future<String?> deployedBuild();

  /// Drops cached files and reloads into the deployed build.
  Future<void> reloadToLatest();
}

AppUpdateSource defaultAppUpdateSource() => platform.createAppUpdateSource();

final _buildPattern = RegExp(r'vanguardBuild\s*=\s*"([^"]+)"');

/// Build id written by web/flutter_bootstrap.js, or null.
String? parseVanguardBuild(String bootstrapJs) =>
    _buildPattern.firstMatch(bootstrapJs)?.group(1);
