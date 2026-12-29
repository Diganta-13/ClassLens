import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/batch_import_models.dart';
import 'api_service.dart';

class BatchImportService {
  static const _jsonTimeout = Duration(seconds: 15);
  static const _uploadTimeout = Duration(seconds: 60);

  final ApiService _apiService;
  final http.Client _client;

  BatchImportService({ApiService? apiService, http.Client? client})
      : _apiService = apiService ?? ApiService(),
        _client = client ?? http.Client();

  Future<Map<String, String>> authHeaders({bool jsonContent = false}) async {
    final token = await _apiService.getToken();
    if (token == null || token.isEmpty) {
      throw const ApiException(
        'Not authenticated. Please sign in again.',
        statusCode: 401,
      );
    }
    return {
      'Authorization': 'Bearer $token',
      if (jsonContent) 'Content-Type': 'application/json',
    };
  }

  Future<List<ImportCandidate>> previewPdfImport({
    required String filePath,
    String? fileName,
  }) async {
    final headers = await authHeaders();
    final uri = Uri.parse('${ApiConfig.importsBaseUrl}/pdf/preview');
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll(headers)
      ..files.add(
        await http.MultipartFile.fromPath(
          'file',
          filePath,
          filename: fileName,
        ),
      );

    final response = await _sendMultipart(request, timeout: _uploadTimeout);
    _ensureSuccess(response, fallback: 'Failed to preview PDF import');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = data['candidates'] as List<dynamic>? ?? const [];
    return candidates
        .map(
          (item) => ImportCandidate.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<ConfirmImportResult> confirmPdfImport({
    required String department,
    required String batchName,
    required String duplicateResolution,
    required List<ImportCandidate> students,
  }) async {
    if (duplicateResolution != 'skip' && duplicateResolution != 'update') {
      throw ArgumentError.value(
        duplicateResolution,
        'duplicateResolution',
        "Must be either 'skip' or 'update'.",
      );
    }

    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse('${ApiConfig.importsBaseUrl}/pdf/confirm');
    final payload = {
      'department': department.trim(),
      'batch_name': batchName.trim(),
      'duplicate_resolution': duplicateResolution,
      'students': students.map((student) => student.toConfirmJson()).toList(),
    };

    final response = await _sendJson(
      () => _client.post(uri, headers: headers, body: jsonEncode(payload)),
    );
    _ensureSuccess(response, fallback: 'Failed to confirm PDF import');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return ConfirmImportResult.fromJson(data);
  }

  Future<List<BatchSummary>> listBatches() async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse(ApiConfig.batchesBaseUrl);

    final response = await _sendJson(() => _client.get(uri, headers: headers));
    _ensureSuccess(response, fallback: 'Failed to load batches');

    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .map((item) => BatchSummary.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<BatchStudent>> listBatchStudents(int batchId) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse('${ApiConfig.batchesBaseUrl}/$batchId/students');

    final response = await _sendJson(() => _client.get(uri, headers: headers));
    _ensureSuccess(response, fallback: 'Failed to load batch students');

    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .map((item) => BatchStudent.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<BatchStudent> addManualStudent({
    required int batchId,
    required String officialName,
    required String registrationNo,
    String? photoPath,
  }) async {
    final uri = Uri.parse('${ApiConfig.batchesBaseUrl}/$batchId/students');
    final trimmedPhotoPath = photoPath?.trim();
    final http.Response response;

    if (trimmedPhotoPath != null && trimmedPhotoPath.isNotEmpty) {
      final headers = await authHeaders();
      final request = http.MultipartRequest('POST', uri)
        ..headers.addAll(headers)
        ..fields['official_name'] = officialName.trim()
        ..fields['registration_no'] = registrationNo.trim()
        ..files.add(
          await http.MultipartFile.fromPath('photo', trimmedPhotoPath),
        );
      response = await _sendMultipart(request, timeout: _uploadTimeout);
    } else {
      final headers = await authHeaders(jsonContent: true);
      final payload = {
        'official_name': officialName.trim(),
        'registration_no': registrationNo.trim(),
      };
      response = await _sendJson(
        () => _client.post(uri, headers: headers, body: jsonEncode(payload)),
      );
    }

    _ensureSuccess(response, fallback: 'Failed to add student');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return BatchStudent.fromJson(data);
  }

  Future<void> deleteBatchStudent({
    required int batchId,
    required int studentId,
  }) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse(
      '${ApiConfig.batchesBaseUrl}/$batchId/students/$studentId',
    );

    final response = await _sendJson(
      () => _client.delete(uri, headers: headers),
    );
    _ensureSuccess(response, fallback: 'Failed to delete student');
  }

  Future<http.Response> _sendJson(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(_jsonTimeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }
  }

  Future<http.Response> _sendMultipart(
    http.MultipartRequest request, {
    required Duration timeout,
  }) async {
    try {
      final streamed = await _client.send(request).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const ApiException('Request timed out. Check backend connection.');
    } on SocketException {
      throw const ApiException('Cannot reach server. Check network or API URL.');
    }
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
