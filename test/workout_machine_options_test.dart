import 'package:flutter_test/flutter_test.dart';

import 'package:firebased/models/machine_catalog_item.dart';
import 'package:firebased/models/machine_catalog_view.dart';
import 'package:firebased/models/machine_history.dart';

MachineCatalogItem _item(String id, {bool retired = false}) =>
    MachineCatalogItem(
      id: id,
      popularName: 'Nome $id',
      scientificName: 'Cientifico $id',
      category: MachineCatalogCategory.peito,
      type: MachineCatalogType.maquina,
      createdByUid: 'admin',
      isRetired: retired,
      loadPerSide: id == 'b',
    );

MachineProfile _profile(String id) => MachineProfile(
      exerciseId: id,
      exerciseName: 'Antigo $id',
      category: MachineCatalogCategory.peito,
      ownerUid: 'u1',
      currentSets: 3,
      currentRepetitions: 10,
      currentWeightKg: 40,
    );

void main() {
  test('offers every active catalog machine, registered or not', () {
    final options = workoutMachineOptions(
      [_profile('a')],
      [_item('a'), _item('b'), _item('c', retired: true)],
      ownerUid: 'u1',
    );
    expect(options.machines.map((m) => m.exerciseId), ['a', 'b']);
    expect(options.registeredIds, {'a'});
    final a = options.machines.firstWhere((m) => m.exerciseId == 'a');
    expect(a.exerciseName, 'Nome a');
    expect(a.currentWeightKg, 40);
    final b = options.machines.firstWhere((m) => m.exerciseId == 'b');
    expect(b.ownerUid, 'u1');
    expect(b.currentSets, isNull);
    expect(b.catalogLoadPerSide, isTrue);
  });

  test('keeps a retired machine only when registered and preserved', () {
    final catalog = [_item('a', retired: true), _item('b', retired: true)];
    final options = workoutMachineOptions(
      [_profile('a'), _profile('b')],
      catalog,
      ownerUid: 'u1',
      preserveIds: {'a'},
    );
    expect(options.machines.map((m) => m.exerciseId), ['a']);
    expect(options.registeredIds, {'a'});
  });

  test('never offers the synthetic warmup', () {
    final options = workoutMachineOptions(
      const [],
      [_item('aquecimento'), _item('x')],
      ownerUid: 'u1',
    );
    expect(options.machines.map((m) => m.exerciseId), ['x']);
  });
}
