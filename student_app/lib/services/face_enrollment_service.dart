import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/face_enrollment_models.dart';
import 'api_service.dart';

class FaceEnrollmentService {
  static const String framesFieldName = 'frames';
  static const int minFrames = 5;
  static const int targetFrames = 6;
  static const int maxFrames = 8;
  static const _timeout = Duration(seconds: 60);

  final ApiService _apiService;
  final http.Client _client;

  FaceEnrollmentService({ApiService? apiService, http.Client? client})
      : _apiService = apiService ?? ApiService(),
        _client = client ?? http.Client();

  Future<FaceEnrollmentResult> enrollFace({
    required List<String> framePaths,
  }) async {
    if (framePaths.length < minFrames) {
      throw ArgumentError.value(
        framePaths,
        'framePaths',
        'At least $minFrames camera frames are required.',
      );
    }

    final token = await _apiService.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(
        'Not authenticated. Please sign in again.',
        statusCode: 401,
      );
    }

    final uri = Uri.parse('${ApiConfig.studentsBaseUrl}/enroll-face');
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token';

    for (final path in framePaths) {
      request.files.add(
        await http.MultipartFile.fromPath(framesFieldName, path),
      );
    }

    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }

    _ensureSuccess(response, fallback: 'Face enrollment failed');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return FaceEnrollmentResult.fromJson(data);
  }

  void _ensureSuccess(http.Response response, {required String fallback}) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        _extractError(response.body, fallback: fallback),
        statusCode: response.statusCode,
      );
    }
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
