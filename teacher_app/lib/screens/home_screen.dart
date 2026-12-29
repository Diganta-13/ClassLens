import 'package:material_ui/material_ui.dart';

import '../services/api_service.dart';
import '../services/batch_import_service.dart';
import '../services/course_service.dart';
import 'batch_pdf_import_screen.dart';
import 'batches_screen.dart';
import 'courses_screen.dart';

class TeacherHomeScreen extends StatelessWidget {
  final AuthUser user;
  final ApiService apiService;
  final VoidCallback onLogout;
  final BatchImportService? batchImportService;
  final CourseService? courseService;

  const TeacherHomeScreen({
    super.key,
    required this.user,
    required this.apiService,
    required this.onLogout,
    this.batchImportService,
    this.courseService,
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
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Batch PDF Import'),
              subtitle: const Text('Upload batch ID-card PDF & review records'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final importService =
                    batchImportService ??
                    BatchImportService(apiService: apiService);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BatchPdfImportScreen(
                      batchImportService: importService,
                      apiService: apiService,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.groups),
              title: const Text('Shared Batches & Students'),
              subtitle: const Text(
                'Browse imported batches & add missing students',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final importService =
                    batchImportService ??
                    BatchImportService(apiService: apiService);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BatchesScreen(
                      batchImportService: importService,
                      apiService: apiService,
                    ),
                  ),
                );
              },
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.class_),
              title: const Text('Courses & Full Batch Roster'),
              subtitle: const Text(
                'Create courses & view full batch rosters',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final resolvedCourseService =
                    courseService ?? CourseService(apiService: apiService);
                final resolvedImportService =
                    batchImportService ??
                    BatchImportService(apiService: apiService);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CoursesScreen(
                      courseService: resolvedCourseService,
                      batchImportService: resolvedImportService,
                    ),
                  ),
                );
              },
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
