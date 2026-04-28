import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/local/local_database.dart';
import '../data/remote/api_client.dart';
import '../data/repositories/syncing_garden_repository.dart';
import '../domain/garden_repository.dart';
import 'session_controller.dart';

const kBackendBaseUrl = String.fromEnvironment(
  'BACKEND_BASE_URL',
  defaultValue: 'http://localhost:8080',
);

final dioProvider = Provider<Dio>((ref) {
  return Dio(BaseOptions(baseUrl: kBackendBaseUrl));
});

final sessionApiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(dioProvider));
});

final sessionControllerProvider =
    StateNotifierProvider<SessionController, SessionState>((ref) {
  final apiClient = ref.watch(sessionApiClientProvider);
  return SessionController(apiClient);
});

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  return LocalDatabase();
});

final authedApiClientProvider = Provider<ApiClient>((ref) {
  final apiClient = ApiClient(ref.watch(dioProvider));
  apiClient.authToken = ref.watch(sessionControllerProvider).token;
  return apiClient;
});

final gardenRepositoryProvider = Provider<GardenRepository>((ref) {
  return SyncingGardenRepository(
    local: ref.watch(localDatabaseProvider),
    remote: ref.watch(authedApiClientProvider),
  );
});

final selectedAreaIdProvider = StateProvider<String?>((ref) => null);
