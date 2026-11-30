import 'app_update_source.dart';

AppUpdateSource createAppUpdateSource() => _NoUpdateSource();

class _NoUpdateSource implements AppUpdateSource {
  @override
  bool get supported => false;

  @override
  String? runningBuild() => null;

  @override
  Future<String?> deployedBuild() async => null;

  @override
  Future<void> reloadToLatest() async {}
}
