import 'package:material_ui/material_ui.dart';

import '../config/api_config.dart';
import '../models/course_models.dart';
import '../services/api_service.dart';
import '../services/course_service.dart';

class CourseRosterScreen extends StatefulWidget {
  final CourseSummary course;
  final String batchLabel;
  final CourseService courseService;

  const CourseRosterScreen({
    super.key,
    required this.course,
    required this.batchLabel,
    required this.courseService,
  });

  @override
  State<CourseRosterScreen> createState() => _CourseRosterScreenState();
}

class _CourseRosterScreenState extends State<CourseRosterScreen> {
  List<RosterStudent>? _roster;
  Map<String, String> _authHeaders = const {};
  bool _authHeadersLoaded = false;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAuthHeaders();
    _loadRoster();
  }

  Future<void> _loadAuthHeaders() async {
    Map<String, String> headers = const {};
    try {
      headers = await widget.courseService.authHeaders();
    } catch (_) {
      headers = const {};
    }
    if (!mounted) return;
    setState(() {
      _authHeaders = headers;
      _authHeadersLoaded = true;
    });
  }

  Future<void> _loadRoster() async {
    if (_roster == null) {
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
      final roster = await widget.courseService.getCourseRoster(
        widget.course.courseId,
      );
      if (!mounted) return;
      setState(() {
        _roster = roster;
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
        _errorMessage = 'Unexpected error occurred while loading roster.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openAddBacklogDialog() async {
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AddBacklogDialog(
        courseId: widget.course.courseId,
        courseService: widget.courseService,
        authHeaders: _authHeaders,
        authHeadersLoaded: _authHeadersLoaded,
      ),
    );
    if (added != true || !mounted) return;
    await _loadRoster();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Backlog student added to course roster.')),
    );
  }

  Future<void> _toggleStudentStatus(RosterStudent student) async {
    final isDropped = student.status.toLowerCase() == 'dropped';
    final nextStatus = isDropped ? 'active' : 'dropped';
    try {
      await widget.courseService.updateRosterStatus(
        courseId: widget.course.courseId,
        studentId: student.studentId,
        status: nextStatus,
      );
      if (!mounted) return;
      await _loadRoster();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDropped
                ? '${student.officialName} restored to course.'
                : '${student.officialName} dropped from course.',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to update student status.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.course.courseCode} Roster')),
      body: RefreshIndicator(
        onRefresh: _loadRoster,
        child: _buildBody(context),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddBacklogDialog,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Backlog'),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final roster = _roster;

    if (_isLoading && roster == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && (roster == null || roster.isEmpty)) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _loadRoster,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    final students = roster ?? const [];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        _buildCourseSummaryCard(context, students.length),
        const SizedBox(height: 16),
        if (_errorMessage != null) ...[
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 12),
        ],
        if (students.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(
                    Icons.people_outline,
                    size: 48,
                    color: Colors.indigo,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No students enrolled yet',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'No students are enrolled in this course roster yet.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          )
        else
          ...students.map(
            (student) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      _buildPhotoThumbnail(
                        student.idPhotoUrl,
                        authHeaders: _authHeaders,
                        authHeadersLoaded: _authHeadersLoaded,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              student.officialName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              student.registrationNo,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Effective from ${student.effectiveFrom}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 6),
                            _RosterStatusChip(status: student.status),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Roster actions',
                        onSelected: (_) => _toggleStudentStatus(student),
                        itemBuilder: (_) {
                          final isDropped =
                              student.status.toLowerCase() == 'dropped';
                          return [
                            PopupMenuItem<String>(
                              value: isDropped ? 'restore' : 'drop',
                              child: Text(
                                isDropped
                                    ? 'Restore to Course'
                                    : 'Drop from Course',
                              ),
                            ),
                          ];
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCourseSummaryCard(BuildContext context, int enrolledCount) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.primaryContainer.withValues(alpha: 0.4),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.indigo.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.indigo.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    widget.course.courseCode,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo,
                    ),
                  ),
                ),
                Text(
                  widget.course.courseName,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              widget.batchLabel,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 2),
            Text(
              'Starts ${widget.course.courseStartDate}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.indigo,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.groups_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$enrolledCount Enrolled',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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

class _RosterStatusChip extends StatelessWidget {
  final String status;

  const _RosterStatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color color;

    switch (status.toLowerCase()) {
      case 'active':
        label = 'Active';
        color = Colors.green.shade700;
      case 'dropped':
        label = 'Dropped';
        color = Colors.red.shade700;
      case 'pending':
        label = 'Pending';
        color = Colors.amber.shade800;
      case 'pending_review':
        label = 'Pending Review';
        color = Colors.amber.shade800;
      default:
        label = status;
        color = Colors.grey.shade700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

Widget _buildPhotoThumbnail(
  String? photoUrl, {
  required Map<String, String> authHeaders,
  required bool authHeadersLoaded,
}) {
  final placeholder = Container(
    width: 48,
    height: 54,
    decoration: BoxDecoration(
      color: Colors.indigo.shade50,
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Icon(Icons.person, color: Colors.indigo, size: 24),
  );

  if (photoUrl == null ||
      photoUrl.trim().isEmpty ||
      !authHeadersLoaded ||
      authHeaders.isEmpty) {
    return placeholder;
  }

  return ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: SizedBox(
      width: 48,
      height: 54,
      child: Image.network(
        ApiConfig.resolveMediaUrl(photoUrl),
        headers: authHeaders,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      ),
    ),
  );
}

class _AddBacklogDialog extends StatefulWidget {
  final int courseId;
  final CourseService courseService;
  final Map<String, String> authHeaders;
  final bool authHeadersLoaded;

  const _AddBacklogDialog({
    required this.courseId,
    required this.courseService,
    required this.authHeaders,
    required this.authHeadersLoaded,
  });

  @override
  State<_AddBacklogDialog> createState() => _AddBacklogDialogState();
}

class _AddBacklogDialogState extends State<_AddBacklogDialog> {
  final _formKey = GlobalKey<FormState>();
  final _regController = TextEditingController();
  final _dateController = TextEditingController();
  bool _isLookingUp = false;
  bool _isSubmitting = false;
  StudentLookupResult? _lookupResult;
  String? _lookupError;

  @override
  void dispose() {
    _regController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final reg = _regController.text.trim();
    if (reg.isEmpty) {
      setState(() => _lookupError = 'Enter a registration number first.');
      return;
    }

    setState(() {
      _isLookingUp = true;
      _lookupResult = null;
      _lookupError = null;
    });

    try {
      final result = await widget.courseService.lookupStudentByRegistrationNo(reg);
      if (!mounted) return;
      setState(() => _lookupResult = result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _lookupError = e.statusCode == 404
            ? 'Not found in shared database. Import their batch PDF or add them in Shared Batches first.'
            : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _lookupError = 'Lookup failed. Check backend connection.');
    } finally {
      if (mounted) {
        setState(() => _isLookingUp = false);
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSubmitting = true;
      _lookupError = null;
    });

    try {
      await widget.courseService.addRosterStudent(
        courseId: widget.courseId,
        registrationNo: _regController.text,
        effectiveFrom: _dateController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _lookupError = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _lookupError = 'Failed to add backlog student.');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Backlog Student'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _regController,
                      decoration: const InputDecoration(
                        labelText: 'Registration No. *',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton(
                      onPressed: _isLookingUp ? null : _lookup,
                      child: _isLookingUp
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Look up'),
                    ),
                  ),
                ],
              ),
              if (_lookupError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _lookupError!,
                  style: TextStyle(color: Colors.red.shade800, fontSize: 13),
                ),
              ],
              if (_lookupResult != null) ...[
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  color: Colors.indigo.shade50.withValues(alpha: 0.4),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        _buildPhotoThumbnail(
                          _lookupResult!.idPhotoUrl,
                          authHeaders: widget.authHeaders,
                          authHeadersLoaded: widget.authHeadersLoaded,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _lookupResult!.officialName,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_lookupResult!.department} — ${_lookupResult!.batchName}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 4),
                              _RosterStatusChip(
                                status: _lookupResult!.verificationStatus,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _dateController,
                decoration: const InputDecoration(
                  labelText: 'Effective From (YYYY-MM-DD, optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Add to Course'),
        ),
      ],
    );
  }
}
