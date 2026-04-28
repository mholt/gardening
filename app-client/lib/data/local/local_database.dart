import '../../domain/activity_event.dart';
import '../../domain/area.dart';
import '../../domain/harvest.dart';
import '../../domain/irrigation_zone.dart';

// LocalDatabase is a placeholder seam for Drift schema/repositories.
class LocalDatabase {
  Future<List<Area>> listAreas() async => [];
  Future<void> saveArea(Area area) async {}
  Future<void> updateArea(Area area) async {}
  Future<void> deleteArea(String areaId) async {}

  Future<List<ActivityEvent>> listEvents({String? areaId}) async => [];
  Future<void> saveEvent(ActivityEvent event) async {}

  Future<List<IrrigationZone>> listIrrigationZones() async => [];
  Future<void> saveIrrigationZone(IrrigationZone zone) async {}

  Future<List<Harvest>> listHarvests({String? areaId}) async => [];
  Future<void> saveHarvest(Harvest harvest) async {}
}
