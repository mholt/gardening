import 'package:flutter_riverpod/legacy.dart';

import '../data/remote/api_client.dart';
import '../domain/app_user.dart';

class SessionState {
  const SessionState({
    this.user,
    this.token,
    this.isLoading = false,
    this.error,
  });

  final AppUser? user;
  final String? token;
  final bool isLoading;
  final String? error;

  bool get isAuthenticated => user != null && token != null;

  SessionState copyWith({
    AppUser? user,
    String? token,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool clearAuth = false,
  }) {
    return SessionState(
      user: clearAuth ? null : (user ?? this.user),
      token: clearAuth ? null : (token ?? this.token),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class SessionController extends StateNotifier<SessionState> {
  SessionController(this._apiClient) : super(const SessionState());

  final ApiClient _apiClient;

  Future<void> register({
    required String email,
    required String name,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final payload = await _apiClient.register(
        email: email,
        name: name,
        password: password,
      );
      _apiClient.authToken = payload.token;
      state = state.copyWith(
        user: payload.user,
        token: payload.token,
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Register failed: $e');
    }
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final payload = await _apiClient.login(email: email, password: password);
      _apiClient.authToken = payload.token;
      state = state.copyWith(
        user: payload.user,
        token: payload.token,
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: 'Login failed: $e');
    }
  }

  Future<void> logout() async {
    try {
      _apiClient.authToken = state.token;
      await _apiClient.logout();
    } catch (_) {
      // Best-effort logout.
    } finally {
      _apiClient.authToken = null;
      state = state.copyWith(clearAuth: true, clearError: true);
    }
  }
}
