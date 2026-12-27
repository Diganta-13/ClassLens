import 'package:material_ui/material_ui.dart';

import '../services/api_service.dart';

class TeacherHomeScreen extends StatelessWidget {
  final AuthUser user;
  final VoidCallback onLogout;

  const TeacherHomeScreen({
    super.key,
    required this.user,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ClassLens Teacher'),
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
            'Teacher Workspace',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              leading: Icon(Icons.upload_file),
              title: Text('Batch PDF Import'),
              subtitle: Text('Available in Phase 2'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.class_),
              title: Text('Courses & Full Batch Roster'),
              subtitle: Text('Available in Phase 3'),
            ),
          ),
          const Card(
            child: ListTile(
              leading: Icon(Icons.qr_code_2),
              title: Text('Classroom Board & Attendance'),
              subtitle: Text('Available in Phases 6–8'),
            ),
          ),
        ],
      ),
    );
  }
}
