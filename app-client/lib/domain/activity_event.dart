class ActivityEvent {
  const ActivityEvent({
    required this.id,
    required this.eventType,
    required this.payloadJson,
    required this.occurredAt,
    this.areaId,
    this.note,
  });

  final String id;
  final String? areaId;
  final String eventType;
  final String payloadJson;
  final DateTime occurredAt;
  final String? note;
}
