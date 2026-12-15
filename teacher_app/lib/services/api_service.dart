import '../config/api_config.dart';

class ApiService {
  const ApiService();

  String get baseUrl => ApiConfig.baseUrl;
  String get healthEndpoint => ApiConfig.healthUrl;
}
