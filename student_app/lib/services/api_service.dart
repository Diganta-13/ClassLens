import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  const ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class AuthUser {
  final int userId;
  final String email;
  final String fullName;
  final String role;
  final String accountStatus;

  const AuthUser({
    required this.userId,
    required this.email,
    required this.fullName,
    required this.role,
    required this.accountStatus,
  });

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      userId: json['user_id'] as int,
      email: json['email'] as String,
      fullName: json['full_name'] as String,
      role: json['role'] as String,
      accountStatus: (json['account_status'] as String?) ?? 'active',
    );
  }
}

class ApiService {
  static const _tokenKey = 'classlens_student_jwt_token';
  static const _timeout = Duration(seconds: 10);

  final http.Client _client;
  final FlutterSecureStorage _storage;

  ApiService({http.Client? client, FlutterSecureStorage? storage})
      : _client = client ?? http.Client(),
        _storage = storage ?? const FlutterSecureStorage();

  Future<String?> getToken() => _storage.read(key: _tokenKey);

  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  Future<void> clearToken() => _storage.delete(key: _tokenKey);

  Future<AuthUser> login({
    required String email,
    required String password,
    required String expectedRole,
  }) async {
    final uri = Uri.parse('${ApiConfig.authBaseUrl}/login');
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email.trim(), 'password': password}),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }

    if (response.statusCode != 200) {
      throw ApiException(
        _extractError(response.body, fallback: 'Login failed'),
        statusCode: response.statusCode,
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final token = data['access_token'] as String;
    final role = data['role'] as String;

    if (role != expectedRole) {
      throw ApiException(
        'Access denied: $expectedRole account required.',
        statusCode: 403,
      );
    }

    await saveToken(token);
    return getMe(token: token);
  }

  Future<AuthUser> getMe({String? token}) async {
    final jwt = token ?? await getToken();
    if (jwt == null || jwt.isEmpty) {
      throw const ApiException('Not authenticated', statusCode: 401);
    }

    final uri = Uri.parse('${ApiConfig.authBaseUrl}/me');
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'Authorization': 'Bearer $jwt',
              'Content-Type': 'application/json',
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }

    if (response.statusCode != 200) {
      if (response.statusCode == 401) {
        await clearToken();
      }
      throw ApiException(
        _extractError(response.body, fallback: 'Failed to load profile'),
        statusCode: response.statusCode,
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return AuthUser.fromJson(data);
  }

  String _extractError(String body, {required String fallback}) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {}
    return fallback;
  }
}
