import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/identity_models.dart';
import 'api_service.dart';

class IdentityService {
  static const String framesFieldName = 'frames';
  static const _lookupTimeout = Duration(seconds: 15);
  static const _verifyTimeout = Duration(seconds: 45);

  final http.Client _client;

  IdentityService({http.Client? client}) : _client = client ?? http.Client();

  Future<StudentLookupResult> lookupRegistration(String registrationNo) async {
    final trimmed = registrationNo.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        registrationNo,
        'registrationNo',
        'Registration number cannot be empty.',
      );
    }

    final uri = Uri.parse(
      '${ApiConfig.studentsBaseUrl}/lookup/${Uri.encodeComponent(trimmed)}',
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(_lookupTimeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }

    _ensureSuccess(response, fallback: 'Failed to look up registration number');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return StudentLookupResult.fromJson(data);
  }

  Future<IdentityVerificationResult> verifyIdentity({
    required String registrationNo,
    required List<String> framePaths,
    required bool livenessPassed,
  }) async {
    final trimmed = registrationNo.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        registrationNo,
        'registrationNo',
        'Registration number cannot be empty.',
      );
    }
    if (framePaths.isEmpty) {
      throw ArgumentError.value(
        framePaths,
        'framePaths',
        'At least one camera frame is required.',
      );
    }

    final uri = Uri.parse('${ApiConfig.studentsBaseUrl}/verify-identity');
    final request = http.MultipartRequest('POST', uri)
      ..fields['registration_no'] = trimmed
      ..fields['liveness_passed'] = livenessPassed.toString();

    for (final path in framePaths) {
      request.files.add(
        await http.MultipartFile.fromPath(framesFieldName, path),
      );
    }

    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(_verifyTimeout);
      response = await http.Response.fromStream(streamed).timeout(_verifyTimeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }

    _ensureSuccess(response, fallback: 'Identity verification failed');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return IdentityVerificationResult.fromJson(data);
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
