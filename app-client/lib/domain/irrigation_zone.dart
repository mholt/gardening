class IrrigationZone {
  const IrrigationZone({
    required this.id,
    required this.name,
    required this.geometryJson,
    required this.scheduleJson,
  });

  final String id;
  final String name;
  final String geometryJson;
  final String scheduleJson;
}
