import 'package:material_ui/material_ui.dart';

import '../services/api_service.dart';

class StudentHomeScreen extends StatelessWidget {
  final AuthUser user;
  final VoidCallback onLogout;

  const StudentHomeScreen({
    super.key,
    required this.user,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClassLens Student'),
        actions: [
          IconButton(
            onPressed: onLogout,
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(user.fullName),
              subtitle: Text('${user.email} • ${user.role.toUpperCase()}'),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Student Workspace',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              leading: Icon(Icons.verified_user),
              title: Text('Face Enrollment'),
              subtitle: Text('Available in Phases 4–5'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.qr_code_scanner),
              title: Text('Scan Attendance QR'),
              subtitle: Text('Available in Phase 8'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.history),
              title: Text('My Course-Wise Attendance'),
              subtitle: Text('Available in Phase 8'),
            ),
          ),
        ],
      ),
    );
  }
}
