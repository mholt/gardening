class Area {
  const Area({
    required this.id,
    required this.lineageId,
    required this.version,
    required this.name,
    required this.areaType,
    required this.geometryJson,
  });

  final String id;
  final String lineageId;
  final int version;
  final String name;
  final String areaType;
  final String geometryJson;
}
