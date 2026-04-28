class Harvest {
  const Harvest({
    required this.id,
    required this.produceCount,
    required this.unit,
    required this.occurredAt,
    this.areaId,
    this.plantingId,
    this.note,
  });

  final String id;
  final String? areaId;
  final String? plantingId;
  final int produceCount;
  final String unit;
  final DateTime occurredAt;
  final String? note;
}
