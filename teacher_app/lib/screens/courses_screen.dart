import 'package:material_ui/material_ui.dart';

import '../models/course_models.dart';
import '../services/api_service.dart';
import '../services/batch_import_service.dart';
import '../services/course_service.dart';
import 'course_roster_screen.dart';
import 'create_course_screen.dart';

class CoursesScreen extends StatefulWidget {
  final CourseService courseService;
  final BatchImportService batchImportService;
  final void Function(CourseSummary course, String batchLabel)? onCourseTap;

  const CoursesScreen({
    super.key,
    required this.courseService,
    required this.batchImportService,
    this.onCourseTap,
  });

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  List<CourseSummary>? _courses;
  Map<int, String> _batchLabels = const {};
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<Map<int, String>> _loadBatchLabels() async {
    try {
      final batches = await widget.batchImportService.listBatches();
      return {
        for (final batch in batches)
          batch.batchId: '${batch.department} — ${batch.batchName}',
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> _loadData() async {
    if (_courses == null) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else {
      setState(() {
        _errorMessage = null;
      });
    }

    try {
      final coursesFuture = widget.courseService.listCourses();
      final batchLabelsFuture = _loadBatchLabels();
      final courses = await coursesFuture;
      final batchLabels = await batchLabelsFuture;
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _batchLabels = batchLabels;
        _errorMessage = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred while loading courses.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openCreateCourse() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CreateCourseScreen(
          courseService: widget.courseService,
          batchImportService: widget.batchImportService,
        ),
      ),
    );
    if (!mounted || created != true) return;
    await _loadData();
  }

  void _handleCourseTap(CourseSummary course, String batchLabel) {
    final callback = widget.onCourseTap;
    if (callback != null) {
      callback(course, batchLabel);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CourseRosterScreen(
          course: course,
          batchLabel: batchLabel,
          courseService: widget.courseService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Courses & Rosters')),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: _buildBody(context),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreateCourse,
        icon: const Icon(Icons.add),
        label: const Text('Create Course'),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final courses = _courses;

    if (_isLoading && courses == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && (courses == null || courses.isEmpty)) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    if (courses == null || courses.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 48),
          const Icon(Icons.class_outlined, size: 64, color: Colors.indigo),
          const SizedBox(height: 16),
          Text(
            'No courses yet',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap "Create Course" below to create a course and automatically enroll a full batch.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        if (_errorMessage != null) ...[
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 12),
        ],
        ...courses.map((course) {
          final batchLabel =
              _batchLabels[course.batchId] ?? 'Batch #${course.batchId}';
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                leading: CircleAvatar(
                  backgroundColor: Colors.indigo.shade50,
                  child: const Icon(Icons.class_, color: Colors.indigo),
                ),
                title: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.indigo.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.indigo.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        course.courseCode,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.indigo,
                        ),
                      ),
                    ),
                    Text(
                      course.courseName,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(batchLabel),
                      const SizedBox(height: 2),
                      Text(
                        'Starts ${course.courseStartDate}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _handleCourseTap(course, batchLabel),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: Colors.red.shade800, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: Colors.red.shade800),
            ),
          ),
        ],
      ),
    );
  }
}
