import 'dart:async';

import '../models/machine_catalog_item.dart';
import '../models/machine_catalog_view.dart';
import '../models/machine_history.dart';
import 'machine_catalog_service.dart';
import 'machine_history_service.dart';

/// Live machine options for creating/editing a workout. Profiles and catalog
/// are watched (not read once) because these screens stay alive in the menu
/// while machines are registered elsewhere.
Stream<WorkoutMachineOptions> watchWorkoutMachineOptions({
  required String ownerUid,
  MachineService machineService = const MachineService(),
  MachineCatalogService? catalogService,
  Set<String> preserveIds = const {},
}) {
  final catalogSource = catalogService ?? MachineCatalogService();
  late final StreamController<WorkoutMachineOptions> controller;
  StreamSubscription<List<MachineProfile>>? profilesSub;
  StreamSubscription<List<MachineCatalogItem>>? catalogSub;
  List<MachineProfile>? profiles;
  List<MachineCatalogItem>? catalog;

  void emit() {
    if (profiles == null || catalog == null) return;
    controller.add(workoutMachineOptions(
      profiles!,
      catalog!,
      ownerUid: ownerUid,
      preserveIds: preserveIds,
    ));
  }

  controller = StreamController<WorkoutMachineOptions>(
    onListen: () {
      profilesSub = machineService.watchForUser(ownerUid).listen((value) {
        profiles = value;
        emit();
      }, onError: controller.addError);
      catalogSub = catalogSource.watchCatalog().listen((value) {
        catalog = value;
        emit();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await profilesSub?.cancel();
      await catalogSub?.cancel();
    },
  );
  return controller.stream;
}

/// Saves an empty profile for each selected machine that has none yet, so the
/// workout can be started (execution needs a profile per machine).
Future<void> ensureWorkoutMachineProfiles({
  required String ownerUid,
  required Iterable<String> machineIds,
  required Map<String, MachineProfile> machinesById,
  required Set<String> registeredIds,
  MachineService machineService = const MachineService(),
}) async {
  for (final id in machineIds) {
    if (registeredIds.contains(id)) continue;
    final machine = machinesById[id];
    if (machine == null) continue;
    await machineService.ensureMachine(
      ownerUid: ownerUid,
      exerciseId: id,
      exerciseName: machine.exerciseName,
      category: machine.category,
    );
  }
}
