import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_service.dart';

void main() {
  runApp(const ClassLensStudentApp());
}

class ClassLensStudentApp extends StatefulWidget {
  final bool skipSessionCheck;

  const ClassLensStudentApp({super.key, this.skipSessionCheck = false});

  @override
  State<ClassLensStudentApp> createState() => _ClassLensStudentAppState();
}

class _ClassLensStudentAppState extends State<ClassLensStudentApp> {
  final ApiService _apiService = ApiService();
  AuthUser? _user;
  bool _checkingSession = true;

  @override
  void initState() {
    super.initState();
    if (widget.skipSessionCheck) {
      _checkingSession = false;
    } else {
      _restoreSession();
    }
  }

  Future<void> _restoreSession() async {
    try {
      final user = await _apiService.getMe();
      if (user.role == 'student' && mounted) {
        setState(() => _user = user);
      } else {
        await _apiService.clearToken();
      }
    } catch (_) {
      // No valid stored session
    } finally {
      if (mounted) {
        setState(() => _checkingSession = false);
      }
    }
  }

  Future<void> _logout() async {
    await _apiService.clearToken();
    if (mounted) {
      setState(() => _user = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ClassLens Student',
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: _checkingSession
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _user != null
          ? StudentHomeScreen(
              user: _user!,
              apiService: _apiService,
              onLogout: _logout,
            )
          : StudentLoginScreen(
              apiService: _apiService,
              onLoginSuccess: (user) => setState(() => _user = user),
            ),
    );
  }
}
