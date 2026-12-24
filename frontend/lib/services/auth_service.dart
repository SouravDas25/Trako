import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import 'api_client.dart';
import 'external_auth_service.dart';

class AuthService {
  final ApiClient _api;
  final ExternalAuthService _external;
  final _storage = const FlutterSecureStorage();

  AuthService({required ApiClient api, required ExternalAuthService external})
      : _api = api,
        _external = external;

  Future<void> _writeToken(String token) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('jwt_token', token);
      return;
    }
    await _storage.write(key: 'jwt_token', value: token);
  }

  Future<String?> _readToken() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('jwt_token');
    }
    return _storage.read(key: 'jwt_token');
  }

  Future<void> _deleteToken() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('jwt_token');
      return;
    }
    await _storage.delete(key: 'jwt_token');
  }

  Future<String?> signIn({
    required String phoneNo,
    required String password,
  }) async {
    final res =
        await _api.post<Map<String, dynamic>>(ApiConfig.authLogin, data: {
      'phoneNo': phoneNo,
      'password': password,
    });
    final token = res['token'] ?? res['jwtToken'];
    if (token is String) {
      await _external.clear();
      await _writeToken(token);
      ApiClient.resetAuthSuppression();
      return token;
    }
    return null;
  }

  Future<String?> signInBasic({
    required String username,
    required String password,
  }) async {
    final res = await _api.post<Map<String, dynamic>>(
      ApiConfig.authLoginBasic,
      data: {
        'username': username,
        'password': password,
      },
    );
    final token = res['token'] ?? res['jwtToken'];
    if (token is String) {
      await _external.clear();
      await _writeToken(token);
      ApiClient.resetAuthSuppression();
      return token;
    }
    return null;
  }

  /// Logs in through the external auth server. Returns null when the user
  /// cancelled.
  Future<String?> signInWithServer(ExternalAuthServer server,
      {void Function()? onReturn}) async {
    final token = await _external.signIn(server, onReturn: onReturn);
    if (token == null) return null;
    await _writeToken(token);
    ApiClient.resetAuthSuppression();
    return token;
  }

  /// Whether an external login can still get a new access token.
  Future<bool> hasServerSession() => _external.hasSession();

  Future<bool> isLoggedIn() async => (await _readToken()) != null;
  Future<void> logout() async {
    try {
      await _external.signOut();
    } finally {
      await _deleteToken();
    }
  }

  Future<String?> getToken() async => _readToken();
}
