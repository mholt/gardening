import '../../domain/activity_event.dart';
import '../../domain/area.dart';
import '../../domain/garden_repository.dart';
import '../../domain/harvest.dart';
import '../../domain/irrigation_zone.dart';
import '../local/local_database.dart';
import '../remote/api_client.dart';

class SyncingGardenRepository implements GardenRepository {
  SyncingGardenRepository({
    required LocalDatabase local,
    required ApiClient remote,
  })  : _local = local,
        _remote = remote;

  final LocalDatabase _local;
  final ApiClient _remote;

  @override
  Future<void> createArea(Area area) async {
    await _local.saveArea(area);
    await _remote.createArea(area);
  }

  @override
  Future<void> updateArea(Area area) async {
    await _local.updateArea(area);
    await _remote.updateArea(area);
  }

  @override
  Future<void> deleteArea(String areaId) async {
    await _local.deleteArea(areaId);
    await _remote.deleteArea(areaId);
  }

  @override
  Future<void> createEvent(ActivityEvent event) async {
    await _local.saveEvent(event);
    await _remote.createEvent(event);
  }

  @override
  Future<List<Area>> listAreas() async {
    final localAreas = await _local.listAreas();
    if (localAreas.isNotEmpty) {
      return localAreas;
    }
    final remoteAreas = await _remote.listAreas();
    for (final area in remoteAreas) {
      await _local.saveArea(area);
    }
    return remoteAreas;
  }

  @override
  Future<List<ActivityEvent>> listEvents({String? areaId}) async {
    final localEvents = await _local.listEvents(areaId: areaId);
    if (localEvents.isNotEmpty) {
      return localEvents;
    }
    final remoteEvents = await _remote.listEvents(areaId: areaId);
    for (final event in remoteEvents) {
      await _local.saveEvent(event);
    }
    return remoteEvents;
  }

  @override
  Future<void> createIrrigationZone(IrrigationZone zone) async {
    await _local.saveIrrigationZone(zone);
    await _remote.createIrrigationZone(zone);
  }

  @override
  Future<List<IrrigationZone>> listIrrigationZones() async {
    final localZones = await _local.listIrrigationZones();
    if (localZones.isNotEmpty) {
      return localZones;
    }

    final remoteZones = await _remote.listIrrigationZones();
    for (final zone in remoteZones) {
      await _local.saveIrrigationZone(zone);
    }
    return remoteZones;
  }

  @override
  Future<void> createHarvest(Harvest harvest) async {
    await _local.saveHarvest(harvest);
    await _remote.createHarvest(harvest);
  }

  @override
  Future<List<Harvest>> listHarvests({String? areaId}) async {
    final localHarvests = await _local.listHarvests(areaId: areaId);
    if (localHarvests.isNotEmpty) {
      return localHarvests;
    }

    final remoteHarvests = await _remote.listHarvests(areaId: areaId);
    for (final harvest in remoteHarvests) {
      await _local.saveHarvest(harvest);
    }
    return remoteHarvests;
  }
}
