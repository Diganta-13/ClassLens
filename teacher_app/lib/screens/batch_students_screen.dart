import 'package:material_ui/material_ui.dart';

import '../config/api_config.dart';
import '../models/batch_import_models.dart';
import '../services/api_service.dart';
import '../services/batch_import_service.dart';
import 'add_manual_student_screen.dart';

class BatchStudentsScreen extends StatefulWidget {
  final BatchSummary batch;
  final BatchImportService batchImportService;
  final ApiService apiService;

  const BatchStudentsScreen({
    super.key,
    required this.batch,
    required this.batchImportService,
    required this.apiService,
  });

  @override
  State<BatchStudentsScreen> createState() => _BatchStudentsScreenState();
}

class _BatchStudentsScreenState extends State<BatchStudentsScreen> {
  List<BatchStudent>? _students;
  Map<String, String> _authHeaders = const {};
  bool _authHeadersLoaded = false;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAuthHeaders();
    _loadStudents();
  }

  Future<void> _loadAuthHeaders() async {
    Map<String, String> headers = const {};
    try {
      headers = await widget.batchImportService.authHeaders();
    } catch (_) {
      headers = const {};
    }
    if (!mounted) return;
    setState(() {
      _authHeaders = headers;
      _authHeadersLoaded = true;
    });
  }

  Future<void> _loadStudents() async {
    if (_students == null) {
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
      final students = await widget.batchImportService.listBatchStudents(
        widget.batch.batchId,
      );
      if (!mounted) return;
      setState(() {
        _students = students;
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
        _errorMessage = 'Unexpected error occurred while loading students.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _openAddStudent() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddManualStudentScreen(
          batch: widget.batch,
          batchImportService: widget.batchImportService,
        ),
      ),
    );
    if (!mounted || added != true) return;
    await _loadStudents();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Student added successfully.')),
    );
  }

  Future<void> _confirmDeleteStudent(BatchStudent student) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete student from batch?'),
        content: Text(
          'Remove ${student.officialName} (${student.registrationNo}) from this batch?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await widget.batchImportService.deleteBatchStudent(
        batchId: widget.batch.batchId,
        studentId: student.studentId,
      );
      if (!mounted) return;
      await _loadStudents();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${student.officialName} deleted from batch.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to delete student.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.batch.department} — ${widget.batch.batchName}'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadStudents,
        child: _buildBody(context),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddStudent,
        icon: const Icon(Icons.person_add),
        label: const Text('Add Student'),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final students = _students;

    if (_isLoading && students == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && (students == null || students.isEmpty)) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildErrorBanner(_errorMessage!),
          const SizedBox(height: 16),
          Center(
            child: FilledButton.icon(
              onPressed: _loadStudents,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ),
        ],
      );
    }

    if (students == null || students.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 48),
          const Icon(Icons.person_outline, size: 64, color: Colors.indigo),
          const SizedBox(height: 16),
          Text(
            'No students in this batch yet',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap "Add Student" below to add a missing student manually.',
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
        ...students.map(
          (student) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    _buildPhotoThumbnail(student.idPhotoUrl),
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
                          const SizedBox(height: 6),
                          _VerificationStatusChip(
                            status: student.verificationStatus,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _confirmDeleteStudent(student),
                      icon: Icon(
                        Icons.delete_outline,
                        color: Colors.red.shade700,
                      ),
                      tooltip: 'Delete student',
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

  Widget _buildPhotoThumbnail(String? photoUrl) {
    final placeholder = Container(
      width: 52,
      height: 58,
      decoration: BoxDecoration(
        color: Colors.indigo.shade50,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(Icons.person, color: Colors.indigo, size: 26),
    );

    if (photoUrl == null ||
        photoUrl.trim().isEmpty ||
        !_authHeadersLoaded ||
        _authHeaders.isEmpty) {
      return placeholder;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 52,
        height: 58,
        child: Image.network(
          ApiConfig.resolveMediaUrl(photoUrl),
          headers: _authHeaders,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => placeholder,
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

class _VerificationStatusChip extends StatelessWidget {
  final String status;

  const _VerificationStatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color color;

    switch (status.toLowerCase()) {
      case 'verified':
        label = 'Verified';
        color = Colors.green.shade700;
      case 'pending':
        label = 'Pending';
        color = Colors.amber.shade800;
      case 'pending_review':
        label = 'Pending Review';
        color = Colors.amber.shade800;
      case 'rejected':
        label = 'Rejected';
        color = Colors.red.shade700;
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
