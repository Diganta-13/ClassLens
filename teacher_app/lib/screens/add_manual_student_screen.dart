import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/batch_import_models.dart';
import '../services/api_service.dart';
import '../services/batch_import_service.dart';

class AddManualStudentScreen extends StatefulWidget {
  final BatchSummary batch;
  final BatchImportService batchImportService;

  const AddManualStudentScreen({
    super.key,
    required this.batch,
    required this.batchImportService,
  });

  @override
  State<AddManualStudentScreen> createState() => _AddManualStudentScreenState();
}

class _AddManualStudentScreenState extends State<AddManualStudentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _regNoController = TextEditingController();

  String? _selectedPhotoPath;
  String? _selectedPhotoName;
  String? _photoError;
  String? _errorMessage;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _regNoController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    setState(() {
      _photoError = null;
      _errorMessage = null;
    });

    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.image,
      );
      if (!mounted || file == null) return;

      final path = file.path;
      if (path == null || path.trim().isEmpty) {
        setState(() {
          _photoError =
              'Could not access the selected image path. Please choose a local image file.';
        });
        return;
      }

      final resolvedName = file.name.isNotEmpty
          ? file.name
          : path.split(Platform.pathSeparator).last;

      setState(() {
        _selectedPhotoPath = path;
        _selectedPhotoName = resolvedName;
        _photoError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _photoError = 'Failed to open image picker. Please try again.';
      });
    }
  }

  void _removePhoto() {
    setState(() {
      _selectedPhotoPath = null;
      _selectedPhotoName = null;
      _photoError = null;
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await widget.batchImportService.addManualStudent(
        batchId: widget.batch.batchId,
        officialName: _nameController.text,
        registrationNo: _regNoController.text,
        photoPath: _selectedPhotoPath,
      );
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
        _errorMessage = 'Unexpected error occurred while saving the student.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Add Student')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Batch: ${widget.batch.department} — ${widget.batch.batchName}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, color: colorScheme.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'ID-card photo is optional. Students added without a photo will remain pending manual Teacher Review before being treated as verified.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_errorMessage != null) ...[
                    _buildErrorBanner(_errorMessage!),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _nameController,
                    enabled: !_isSubmitting,
                    decoration: const InputDecoration(
                      labelText: 'Official Name',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (value) =>
                        (value == null || value.trim().isEmpty)
                            ? 'Enter official name'
                            : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _regNoController,
                    enabled: !_isSubmitting,
                    decoration: const InputDecoration(
                      labelText: 'Registration No.',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    validator: (value) =>
                        (value == null || value.trim().isEmpty)
                            ? 'Enter registration number'
                            : null,
                  ),
                  const SizedBox(height: 16),
                  _buildPhotoPickerCard(context),
                  if (_photoError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _photoError!,
                      style: TextStyle(
                        color: Colors.red.shade800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _isSubmitting ? null : _submit,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save Student'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoPickerCard(BuildContext context) {
    final photoPath = _selectedPhotoPath;

    if (photoPath == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Icon(
                Icons.add_photo_alternate_outlined,
                size: 40,
                color: Colors.indigo,
              ),
              const SizedBox(height: 8),
              Text(
                'ID-Card Photo',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _pickPhoto,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose Image (Optional)'),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 64,
                    height: 72,
                    child: Image.file(
                      File(photoPath),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: Colors.indigo.shade50,
                        child: const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.indigo,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _selectedPhotoName ?? 'Selected image',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                IconButton(
                  onPressed: _isSubmitting ? null : _removePhoto,
                  icon: const Icon(Icons.close),
                  tooltip: 'Remove photo',
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _pickPhoto,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Change'),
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
