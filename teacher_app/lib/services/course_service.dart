import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/course_models.dart';
import 'api_service.dart';

class CourseService {
  static const _timeout = Duration(seconds: 15);

  final ApiService _apiService;
  final http.Client _client;

  CourseService({ApiService? apiService, http.Client? client})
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

  Future<CreateCourseResult> createCourse({
    required String courseCode,
    required String courseName,
    required int batchId,
    required String courseStartDate,
  }) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse(ApiConfig.coursesBaseUrl);
    final payload = {
      'course_code': courseCode.trim(),
      'course_name': courseName.trim(),
      'batch_id': batchId,
      'course_start_date': courseStartDate.trim(),
    };

    final response = await _send(
      () => _client.post(uri, headers: headers, body: jsonEncode(payload)),
    );
    _ensureSuccess(response, fallback: 'Failed to create course');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return CreateCourseResult.fromJson(data);
  }

  Future<List<CourseSummary>> listCourses() async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse(ApiConfig.coursesBaseUrl);

    final response = await _send(() => _client.get(uri, headers: headers));
    _ensureSuccess(response, fallback: 'Failed to load courses');

    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .map((item) => CourseSummary.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<RosterStudent>> getCourseRoster(int courseId) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse('${ApiConfig.coursesBaseUrl}/$courseId/roster');

    final response = await _send(() => _client.get(uri, headers: headers));
    _ensureSuccess(response, fallback: 'Failed to load course roster');

    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .map((item) => RosterStudent.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<RosterStudent> addRosterStudent({
    required int courseId,
    required String registrationNo,
    String? effectiveFrom,
  }) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse('${ApiConfig.coursesBaseUrl}/$courseId/roster');
    final trimmedDate = effectiveFrom?.trim();
    final payload = <String, dynamic>{
      'registration_no': registrationNo.trim(),
      if (trimmedDate != null && trimmedDate.isNotEmpty)
        'effective_from': trimmedDate,
    };

    final response = await _send(
      () => _client.post(uri, headers: headers, body: jsonEncode(payload)),
    );
    _ensureSuccess(response, fallback: 'Failed to add student to roster');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return RosterStudent.fromJson(data);
  }

  Future<StudentLookupResult> lookupStudentByRegistrationNo(
    String registrationNo,
  ) async {
    final headers = await authHeaders(jsonContent: true);
    final uri = Uri.parse('${ApiConfig.baseUrl}/api/v1/students/lookup')
        .replace(queryParameters: {'registration_no': registrationNo.trim()});

    final response = await _send(() => _client.get(uri, headers: headers));
    _ensureSuccess(response, fallback: 'Failed to look up student');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return StudentLookupResult.fromJson(data);
  }

  Future<RosterStudent> updateRosterStatus({
    required int courseId,
    required int studentId,
    required String status,
  }) async {
    final headers = await authHeaders(jsonContent: true);
    final uri =
        Uri.parse('${ApiConfig.coursesBaseUrl}/$courseId/roster/$studentId');
    final payload = {'status': status};

    final response = await _send(
      () => _client.patch(uri, headers: headers, body: jsonEncode(payload)),
    );
    _ensureSuccess(response, fallback: 'Failed to update roster status');

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return RosterStudent.fromJson(data);
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(_timeout);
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
