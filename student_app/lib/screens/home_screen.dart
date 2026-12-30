import 'package:material_ui/material_ui.dart';

import '../services/api_service.dart';
import '../services/identity_service.dart';
import 'registration_lookup_screen.dart';

class StudentHomeScreen extends StatelessWidget {
  final AuthUser user;
  final VoidCallback onLogout;
  final IdentityService? identityService;

  const StudentHomeScreen({
    super.key,
    required this.user,
    required this.onLogout,
    this.identityService,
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
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.verified_user),
              title: const Text('Identity Verification'),
              subtitle: const Text(
                'Verify student record (Face enrollment in Phase 5)',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RegistrationLookupScreen(
                      identityService: identityService ?? IdentityService(),
                    ),
                  ),
                );
              },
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
