import 'package:material_ui/material_ui.dart';

import '../config/api_config.dart';
import '../models/batch_import_models.dart';
import '../services/api_service.dart';
import '../services/batch_import_service.dart';

class BatchImportPreviewScreen extends StatefulWidget {
  final List<ImportCandidate> initialCandidates;
  final BatchImportService batchImportService;
  final ApiService apiService;

  const BatchImportPreviewScreen({
    super.key,
    required this.initialCandidates,
    required this.batchImportService,
    required this.apiService,
  });

  @override
  State<BatchImportPreviewScreen> createState() =>
      _BatchImportPreviewScreenState();
}

class _BatchImportPreviewScreenState extends State<BatchImportPreviewScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _departmentController;
  late final TextEditingController _batchNameController;
  late List<ImportCandidate> _candidates;

  Map<String, String> _authHeaders = const {};
  bool _authHeadersLoaded = false;
  String _duplicateResolution = 'skip';
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _candidates = List<ImportCandidate>.from(widget.initialCandidates);
    _departmentController = TextEditingController(
      text: _firstNonEmpty(_candidates.map((c) => c.department)),
    );
    _batchNameController = TextEditingController(
      text: _firstNonEmpty(_candidates.map((c) => c.batchName)),
    );
    _loadAuthHeaders();
  }

  @override
  void dispose() {
    _departmentController.dispose();
    _batchNameController.dispose();
    super.dispose();
  }

  String _firstNonEmpty(Iterable<String> values) {
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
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

  bool get _hasDuplicates => _candidates.any((c) => c.isDuplicate);

  int get _needsReviewCount => _candidates.where((c) => c.needsReview).length;

  int get _duplicateCount => _candidates.where((c) => c.isDuplicate).length;

  Future<void> _editCandidate(int index) async {
    final current = _candidates[index];
    final updated = await showDialog<ImportCandidate>(
      context: context,
      builder: (_) => _EditCandidateDialog(candidate: current),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _candidates[index] = updated;
      _errorMessage = null;
    });
  }

  void _removeCandidate(int index) {
    final removed = _candidates[index];
    setState(() {
      _candidates.removeAt(index);
      _errorMessage = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Removed ${removed.officialName}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              final insertIndex = index.clamp(0, _candidates.length);
              _candidates.insert(insertIndex, removed);
            });
          },
        ),
      ),
    );
  }

  Future<void> _confirmImport() async {
    final department = _departmentController.text.trim();
    final batchName = _batchNameController.text.trim();
    final formValid = _formKey.currentState?.validate() ?? false;

    if (!formValid || department.isEmpty || batchName.isEmpty) {
      setState(() {
        _errorMessage = 'Please enter both Department and Batch Name.';
      });
      return;
    }

    if (_candidates.isEmpty) {
      setState(() {
        _errorMessage = 'No students left to import. Go back and re-upload.';
      });
      return;
    }

    final hasBlankStudent = _candidates.any(
      (c) => c.registrationNo.trim().isEmpty || c.officialName.trim().isEmpty,
    );
    if (hasBlankStudent) {
      setState(() {
        _errorMessage =
            'Every student must have a non-empty Official Name and Registration No.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.batchImportService.confirmPdfImport(
        department: department,
        batchName: batchName,
        duplicateResolution: _duplicateResolution,
        students: _candidates,
      );
      if (!mounted) return;
      await _showSuccessDialog(result);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred while saving the import.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _showSuccessDialog(ConfirmImportResult result) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline, color: Colors.green),
            SizedBox(width: 8),
            Text('Import Complete'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Batch import has been saved successfully.'),
            const SizedBox(height: 16),
            _ResultCountRow(label: 'Created', count: result.created),
            const SizedBox(height: 6),
            _ResultCountRow(label: 'Updated', count: result.updated),
            const SizedBox(height: 6),
            _ResultCountRow(label: 'Skipped', count: result.skipped),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  String _duplicateLabel(String? source) {
    switch (source) {
      case 'pdf':
        return 'Duplicate (PDF)';
      case 'database':
        return 'Duplicate (DB)';
      default:
        return 'Duplicate';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Review Import Preview')),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildBatchInfoCard(context),
                  const SizedBox(height: 16),
                  _buildSummaryCard(context),
                  if (_hasDuplicates) ...[
                    const SizedBox(height: 16),
                    _buildDuplicateResolutionCard(context),
                  ],
                  const SizedBox(height: 16),
                  if (_candidates.isEmpty)
                    _buildEmptyStateCard(context)
                  else
                    ...List.generate(
                      _candidates.length,
                      (index) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildCandidateCard(
                          context,
                          _candidates[index],
                          index,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomBar(context),
    );
  }

  Widget _buildBatchInfoCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Batch Details',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _departmentController,
              enabled: !_isSubmitting,
              decoration: const InputDecoration(
                labelText: 'Department',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.apartment_outlined),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter a department'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _batchNameController,
              enabled: !_isSubmitting,
              decoration: const InputDecoration(
                labelText: 'Batch Name',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.groups_outlined),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter a batch name'
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context) {
    final needsReview = _needsReviewCount;
    final duplicates = _duplicateCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _StatusBadge(
              icon: Icons.people_outline,
              label: 'Total: ${_candidates.length}',
              color: Colors.indigo,
            ),
            _StatusBadge(
              icon: needsReview > 0
                  ? Icons.warning_amber_rounded
                  : Icons.check_circle_outline,
              label: 'Needs Review: $needsReview',
              color: needsReview > 0
                  ? Colors.amber.shade800
                  : Colors.green.shade700,
            ),
            _StatusBadge(
              icon: Icons.copy_all_outlined,
              label: 'Duplicates: $duplicates',
              color: duplicates > 0 ? Colors.red.shade700 : Colors.grey.shade700,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDuplicateResolutionCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.content_copy, color: Colors.red.shade700, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Duplicate Handling',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Choose how to handle students flagged as duplicates when saving.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment<String>(
                  value: 'skip',
                  label: Text('Skip duplicates'),
                  icon: Icon(Icons.skip_next),
                ),
                ButtonSegment<String>(
                  value: 'update',
                  label: Text('Update existing'),
                  icon: Icon(Icons.sync),
                ),
              ],
              selected: {_duplicateResolution},
              onSelectionChanged: _isSubmitting
                  ? null
                  : (selection) {
                      setState(() {
                        _duplicateResolution = selection.first;
                      });
                    },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyStateCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.person_off_outlined, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(
              'No students remaining',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Go back and re-upload the PDF to extract student records again.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCandidateCard(
    BuildContext context,
    ImportCandidate candidate,
    int index,
  ) {
    final confidencePercent = (candidate.confidence * 100).round();
    final Color confidenceColor;
    if (candidate.confidence < 0.5) {
      confidenceColor = Colors.red.shade700;
    } else if (candidate.confidence < 0.8) {
      confidenceColor = Colors.amber.shade800;
    } else {
      confidenceColor = Colors.green.shade700;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildPhotoThumbnail(candidate.idPhotoPreviewUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        candidate.officialName,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        candidate.registrationNo,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _StatusBadge(
                            label: '$confidencePercent%',
                            color: confidenceColor,
                          ),
                          if (candidate.isDuplicate)
                            _StatusBadge(
                              icon: Icons.copy_all_outlined,
                              label: _duplicateLabel(candidate.duplicateSource),
                              color: Colors.red.shade700,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (candidate.warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: candidate.warnings
                    .map(
                      (warning) => _StatusBadge(
                        icon: Icons.warning_amber_rounded,
                        label: warning,
                        color: Colors.amber.shade800,
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: _isSubmitting ? null : () => _editCandidate(index),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
                const SizedBox(width: 4),
                TextButton.icon(
                  onPressed: _isSubmitting ? null : () => _removeCandidate(index),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoThumbnail(String? previewUrl) {
    final placeholder = Container(
      width: 56,
      height: 64,
      decoration: BoxDecoration(
        color: Colors.indigo.shade50,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Icon(Icons.person, color: Colors.indigo, size: 28),
    );

    if (previewUrl == null ||
        previewUrl.trim().isEmpty ||
        !_authHeadersLoaded ||
        _authHeaders.isEmpty) {
      return placeholder;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: 56,
        height: 64,
        child: Image.network(
          ApiConfig.resolveMediaUrl(previewUrl),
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

  Widget _buildBottomBar(BuildContext context) {
    return Material(
      elevation: 4,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    _buildErrorBanner(_errorMessage!),
                    const SizedBox(height: 10),
                  ],
                  FilledButton(
                    onPressed: (_candidates.isEmpty || _isSubmitting)
                        ? null
                        : _confirmImport,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text('Confirm & Save Import (${_candidates.length})'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditCandidateDialog extends StatefulWidget {
  final ImportCandidate candidate;

  const _EditCandidateDialog({required this.candidate});

  @override
  State<_EditCandidateDialog> createState() => _EditCandidateDialogState();
}

class _EditCandidateDialogState extends State<_EditCandidateDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _regNoController;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.candidate.officialName);
    _regNoController =
        TextEditingController(text: widget.candidate.registrationNo);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _regNoController.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      widget.candidate.copyWith(
        officialName: _nameController.text.trim(),
        registrationNo: _regNoController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Student'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Official Name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter official name'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _regNoController,
              decoration: const InputDecoration(
                labelText: 'Registration No.',
                border: OutlineInputBorder(),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter registration number'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color color;

  const _StatusBadge({
    this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultCountRow extends StatelessWidget {
  final String label;
  final int count;

  const _ResultCountRow({required this.label, required this.count});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(
          '$count',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
