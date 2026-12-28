import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_service.dart';

void main() {
  runApp(const ClassLensTeacherApp());
}

class ClassLensTeacherApp extends StatefulWidget {
  final bool skipSessionCheck;

  const ClassLensTeacherApp({super.key, this.skipSessionCheck = false});

  @override
  State<ClassLensTeacherApp> createState() => _ClassLensTeacherAppState();
}

class _ClassLensTeacherAppState extends State<ClassLensTeacherApp> {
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
      if (user.role == 'teacher' && mounted) {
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
      title: 'ClassLens Teacher',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: _checkingSession
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _user != null
          ? TeacherHomeScreen(
              user: _user!,
              apiService: _apiService,
              onLogout: _logout,
            )
          : TeacherLoginScreen(
              apiService: _apiService,
              onLoginSuccess: (user) => setState(() => _user = user),
            ),
    );
  }
}
