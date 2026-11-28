import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api_client.dart';

const _tokenStorageKey = 'aiden_auth_token';
const _emailStorageKey = 'aiden_auth_email';

class AuthState {
  final bool isAuthenticated;
  final String? token;
  final String? email;
  final String? name;

  AuthState({required this.isAuthenticated, this.token, this.email, this.name});
}

class AuthNotifier extends StateNotifier<AuthState> {
  final ApiClient apiClient;

  /// Called after the session is cleared because the server rejected the token.
  void Function()? onSessionExpired;

  AuthNotifier(this.apiClient) : super(AuthState(isAuthenticated: false)) {
    _restoreSession();
    apiClient.onUnauthorized = () {
      if (state.isAuthenticated) {
        logout();
        onSessionExpired?.call();
      }
    };
  }

  Map<String, dynamic>? _decodePayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;

      String payloadStr = parts[1];
      // Pad base64Url string if needed
      while (payloadStr.length % 4 != 0) {
        payloadStr += '=';
      }

      final payloadBytes = base64Url.decode(payloadStr);
      final payload = jsonDecode(utf8.decode(payloadBytes));
      return payload is Map<String, dynamic> ? payload : null;
    } catch (_) {
      return null;
    }
  }

  String? _decodeNameFromToken(String token) => _decodePayload(token)?['name'];

  bool _isExpired(String token) {
    final exp = _decodePayload(token)?['exp'];
    if (exp is! num) return false;
    final expiry = DateTime.fromMillisecondsSinceEpoch((exp * 1000).toInt());
    return DateTime.now().isAfter(expiry);
  }

  /// Keeps the user signed in across page refreshes.
  void _restoreSession() {
    try {
      final token = html.window.localStorage[_tokenStorageKey];
      if (token == null || token.isEmpty) return;
      if (_isExpired(token)) {
        _clearStorage();
        return;
      }
      apiClient.setToken(token);
      state = AuthState(
        isAuthenticated: true,
        token: token,
        email: html.window.localStorage[_emailStorageKey],
        name: _decodeNameFromToken(token),
      );
    } catch (_) {
      // Storage unavailable (private mode etc.) — fall back to the login screen.
    }
  }

  void _persist(String token, String? email) {
    try {
      html.window.localStorage[_tokenStorageKey] = token;
      if (email != null) html.window.localStorage[_emailStorageKey] = email;
    } catch (_) {}
  }

  void _clearStorage() {
    try {
      html.window.localStorage.remove(_tokenStorageKey);
      html.window.localStorage.remove(_emailStorageKey);
    } catch (_) {}
  }

  Future<void> loginWithEmail(String email, String password) async {
    final token = await apiClient.loginWithEmail(email, password);
    if (token != null) {
      apiClient.setToken(token);
      _persist(token, email);
      final name = _decodeNameFromToken(token);
      state = AuthState(isAuthenticated: true, token: token, email: email, name: name);
    } else {
      throw Exception('Invalid credentials');
    }
  }

  void loginWithToken(String token) {
    apiClient.setToken(token);
    _persist(token, null);
    final name = _decodeNameFromToken(token);
    state = AuthState(isAuthenticated: true, token: token, name: name);
  }

  Future<void> registerUser(String email, String fullName, String password) async {
    await apiClient.registerUser(email, fullName, password);
  }

  void logout() {
    apiClient.setToken(null);
    _clearStorage();
    state = AuthState(isAuthenticated: false);
  }
}

// Singleton API instance shared across providers
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier(ref.read(apiClientProvider));
});
