import 'activity_event.dart';
import 'area.dart';
import 'harvest.dart';
import 'irrigation_zone.dart';

abstract class GardenRepository {
  Future<List<Area>> listAreas();
  Future<void> createArea(Area area);
  Future<void> updateArea(Area area);
  Future<void> deleteArea(String areaId);
  Future<List<ActivityEvent>> listEvents({String? areaId});
  Future<void> createEvent(ActivityEvent event);
  Future<List<IrrigationZone>> listIrrigationZones();
  Future<void> createIrrigationZone(IrrigationZone zone);
  Future<List<Harvest>> listHarvests({String? areaId});
  Future<void> createHarvest(Harvest harvest);
}
