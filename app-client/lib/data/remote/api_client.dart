import 'package:dio/dio.dart';

import '../../domain/activity_event.dart';
import '../../domain/app_user.dart';
import '../../domain/area.dart';
import '../../domain/harvest.dart';
import '../../domain/irrigation_zone.dart';

class AuthPayload {
  const AuthPayload({required this.token, required this.user});

  final String token;
  final AppUser user;
}

class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;
  String? authToken;

  Options _authOptions() {
    if (authToken == null || authToken!.isEmpty) {
      return Options();
    }
    return Options(headers: {'Authorization': 'Bearer $authToken'});
  }

  Future<AuthPayload> register({
    required String email,
    required String name,
    required String password,
  }) async {
    final response = await _dio.post('/api/v1/auth/register', data: {
      'email': email,
      'name': name,
      'password': password,
    });

    final token = response.data['token'] as String;
    final user = _mapUser(response.data['user'] as Map<String, dynamic>);
    return AuthPayload(token: token, user: user);
  }

  Future<AuthPayload> login({
    required String email,
    required String password,
  }) async {
    final response = await _dio.post('/api/v1/auth/login', data: {
      'email': email,
      'password': password,
    });

    final token = response.data['token'] as String;
    final user = _mapUser(response.data['user'] as Map<String, dynamic>);
    return AuthPayload(token: token, user: user);
  }

  Future<AppUser> me() async {
    final response = await _dio.get('/api/v1/auth/me', options: _authOptions());
    return _mapUser(response.data['user'] as Map<String, dynamic>);
  }

  Future<void> logout() async {
    await _dio.post('/api/v1/auth/logout', options: _authOptions());
  }

  AppUser _mapUser(Map<String, dynamic> item) {
    return AppUser(
      id: item['id'] as String,
      email: item['email'] as String,
      name: item['name'] as String,
    );
  }

  Future<List<Area>> listAreas() async {
    final response = await _dio.get('/api/v1/areas', options: _authOptions());
    final items = (response.data['items'] as List<dynamic>? ?? []);
    return items
        .map((item) => Area(
              id: item['id'] as String,
              lineageId: item['lineageId'] as String? ?? item['id'] as String,
              version: item['version'] as int? ?? 1,
              name: item['name'] as String,
              areaType: item['areaType'] as String,
              geometryJson: item['geometryJson'] as String,
            ))
        .toList();
  }

  Future<void> createArea(Area area) async {
    await _dio.post('/api/v1/areas',
        data: {
      'id': area.id,
      'lineageId': area.lineageId,
      'name': area.name,
      'areaType': area.areaType,
      'geometryJson': area.geometryJson,
    }, options: _authOptions());
  }

  Future<void> updateArea(Area area) async {
    await _dio.patch('/api/v1/areas/${area.id}',
        data: {
      'version': area.version,
      'name': area.name,
      'areaType': area.areaType,
      'geometryJson': area.geometryJson,
    }, options: _authOptions());
  }

  Future<void> deleteArea(String areaId) async {
    await _dio.delete('/api/v1/areas/$areaId', options: _authOptions());
  }

  Future<List<ActivityEvent>> listEvents({String? areaId}) async {
    final response = await _dio.get('/api/v1/activity-events',
        queryParameters: areaId == null ? null : {'areaId': areaId},
        options: _authOptions());
    final items = (response.data['items'] as List<dynamic>? ?? []);
    return items
        .map((item) => ActivityEvent(
              id: item['id'] as String,
              areaId: item['areaId'] as String?,
              eventType: item['eventType'] as String,
              payloadJson: item['payloadJson'] as String,
              occurredAt: DateTime.parse(item['occurredAt'] as String),
              note: item['note'] as String?,
            ))
        .toList();
  }

  Future<void> createEvent(ActivityEvent event) async {
    await _dio.post('/api/v1/activity-events',
        data: {
      'id': event.id,
      'areaId': event.areaId,
      'eventType': event.eventType,
      'payloadJson': event.payloadJson,
      'occurredAt': event.occurredAt.toUtc().toIso8601String(),
      'note': event.note,
    }, options: _authOptions());
  }

  Future<List<IrrigationZone>> listIrrigationZones() async {
    final response =
        await _dio.get('/api/v1/irrigation-zones', options: _authOptions());
    final items = (response.data['items'] as List<dynamic>? ?? []);
    return items
        .map((item) => IrrigationZone(
              id: item['id'] as String,
              name: item['name'] as String,
              geometryJson: item['geometryJson'] as String,
              scheduleJson: item['scheduleJson'] as String,
            ))
        .toList();
  }

  Future<void> createIrrigationZone(IrrigationZone zone) async {
    await _dio.post('/api/v1/irrigation-zones',
        data: {
      'id': zone.id,
      'name': zone.name,
      'geometryJson': zone.geometryJson,
      'scheduleJson': zone.scheduleJson,
    }, options: _authOptions());
  }

  Future<List<Harvest>> listHarvests({String? areaId}) async {
    final response = await _dio.get('/api/v1/harvests',
        queryParameters: areaId == null ? null : {'areaId': areaId},
        options: _authOptions());
    final items = (response.data['items'] as List<dynamic>? ?? []);
    return items
        .map((item) => Harvest(
              id: item['id'] as String,
              areaId: item['areaId'] as String?,
              plantingId: item['plantingId'] as String?,
              produceCount: item['produceCount'] as int,
              unit: item['unit'] as String,
              occurredAt: DateTime.parse(item['occurredAt'] as String),
              note: item['note'] as String?,
            ))
        .toList();
  }

  Future<void> createHarvest(Harvest harvest) async {
    await _dio.post('/api/v1/harvests',
        data: {
      'id': harvest.id,
      'areaId': harvest.areaId,
      'plantingId': harvest.plantingId,
      'produceCount': harvest.produceCount,
      'unit': harvest.unit,
      'occurredAt': harvest.occurredAt.toUtc().toIso8601String(),
      'note': harvest.note,
    }, options: _authOptions());
  }
}
