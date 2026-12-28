import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models/batch_import_models.dart';
import '../services/api_service.dart';
import '../services/batch_import_service.dart';
import 'batch_import_preview_screen.dart';

class BatchPdfImportScreen extends StatefulWidget {
  final BatchImportService batchImportService;
  final ApiService apiService;

  const BatchPdfImportScreen({
    super.key,
    required this.batchImportService,
    required this.apiService,
  });

  @override
  State<BatchPdfImportScreen> createState() => _BatchPdfImportScreenState();
}

class _BatchPdfImportScreenState extends State<BatchPdfImportScreen> {
  String? _selectedFilePath;
  String? _selectedFileName;
  int? _selectedFileSizeBytes;
  bool _isUploading = false;
  String? _errorMessage;
  List<ImportCandidate>? _candidates;

  Future<void> _pickPdf() async {
    setState(() {
      _errorMessage = null;
    });

    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
      );
      if (!mounted || file == null) return;

      final path = file.path;
      if (path == null || path.trim().isEmpty) {
        setState(() {
          _errorMessage =
              'Could not access the selected PDF file path. Please choose a local PDF file.';
        });
        return;
      }

      final ioFile = File(path);
      final int fileSize = await ioFile.length();
      if (!mounted) return;

      final resolvedName = file.name.isNotEmpty
          ? file.name
          : path.split(Platform.pathSeparator).last;

      setState(() {
        _selectedFilePath = path;
        _selectedFileName = resolvedName;
        _selectedFileSizeBytes = fileSize;
        _candidates = null;
        _errorMessage = null;
      });
    } on FileSystemException {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not read the selected PDF file. Please try choosing it again.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to open PDF picker. Please try again.';
      });
    }
  }

  void _clearSelection() {
    setState(() {
      _selectedFilePath = null;
      _selectedFileName = null;
      _selectedFileSizeBytes = null;
      _candidates = null;
      _errorMessage = null;
    });
  }

  Future<void> _extractAndPreview() async {
    final filePath = _selectedFilePath;
    if (filePath == null || filePath.trim().isEmpty) {
      setState(() {
        _errorMessage = 'Please choose a PDF file first.';
      });
      return;
    }

    setState(() {
      _isUploading = true;
      _errorMessage = null;
    });

    try {
      final extracted = await widget.batchImportService.previewPdfImport(
        filePath: filePath,
        fileName: _selectedFileName,
      );
      if (!mounted) return;

      if (extracted.isEmpty) {
        setState(() {
          _candidates = extracted;
        });
        return;
      }

      setState(() {
        _candidates = null;
        _isUploading = false;
      });

      final confirmed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => BatchImportPreviewScreen(
            initialCandidates: extracted,
            batchImportService: widget.batchImportService,
            apiService: widget.apiService,
          ),
        ),
      );
      if (!mounted) return;
      if (confirmed == true) {
        _clearSelection();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred while processing the PDF.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    final kb = bytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(1)} KB';
    }
    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;

    return Scaffold(
      appBar: AppBar(title: const Text('Batch PDF Import')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildInstructionCard(context),
                const SizedBox(height: 16),
                if (_errorMessage != null) ...[
                  _buildErrorBanner(_errorMessage!),
                  const SizedBox(height: 16),
                ],
                _buildSelectionCard(context),
                const SizedBox(height: 16),
                _buildExtractButton(),
                if (_isUploading) ...[
                  const SizedBox(height: 12),
                  _buildUploadingStatus(context),
                ],
                if (candidates != null) ...[
                  const SizedBox(height: 24),
                  _buildPreviewSummary(context, candidates),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInstructionCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      color: colorScheme.primaryContainer.withValues(alpha: 0.45),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, color: colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Upload the official batch ID-card PDF to extract Registration No., Name, Department, Batch, and ID portrait for review before saving.',
                style: Theme.of(context).textTheme.bodyMedium,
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

  Widget _buildSelectionCard(BuildContext context) {
    if (_selectedFilePath == null) {
      return CustomPaint(
        painter: _DashedBorderPainter(
          color: Colors.indigo.shade200,
          radius: 12,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.upload_file,
                size: 48,
                color: Colors.indigo,
              ),
              const SizedBox(height: 12),
              Text(
                'No PDF selected',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select a .pdf file containing batch student ID cards',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _isUploading ? null : _pickPdf,
                icon: const Icon(Icons.folder_open),
                label: const Text('Choose PDF'),
              ),
            ],
          ),
        ),
      );
    }

    final sizeLabel = _selectedFileSizeBytes != null
        ? _formatFileSize(_selectedFileSizeBytes!)
        : 'Unknown size';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: Colors.indigo.shade50,
                  child: const Icon(
                    Icons.picture_as_pdf,
                    color: Colors.indigo,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _selectedFileName ?? 'Selected PDF',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sizeLabel,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _isUploading ? null : _clearSelection,
                  icon: const Icon(Icons.close),
                  tooltip: 'Remove PDF',
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _isUploading ? null : _pickPdf,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Change PDF'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExtractButton() {
    return FilledButton(
      onPressed:
          (_selectedFilePath == null || _isUploading) ? null : _extractAndPreview,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
      child: _isUploading
          ? const SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Text('Extract & Preview'),
    );
  }

  Widget _buildUploadingStatus(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(
          height: 16,
          width: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            'Uploading PDF & extracting records...',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewSummary(
    BuildContext context,
    List<ImportCandidate> candidates,
  ) {
    final needsReviewCount =
        candidates.where((candidate) => candidate.needsReview).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Extraction Summary',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _SummaryChip(
                      icon: Icons.people_outline,
                      label: 'Extracted: ${candidates.length}',
                      color: Colors.indigo,
                    ),
                    _SummaryChip(
                      icon: needsReviewCount > 0
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle_outline,
                      label: 'Needs review: $needsReviewCount',
                      color: needsReviewCount > 0
                          ? Colors.amber.shade800
                          : Colors.green.shade700,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (candidates.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No student records were found in this PDF.'),
            ),
          )
        else
          Card(
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: candidates.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final candidate = candidates[index];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: candidate.needsReview
                        ? Colors.amber.shade50
                        : Colors.indigo.shade50,
                    child: Icon(
                      candidate.needsReview
                          ? Icons.warning_amber_rounded
                          : Icons.person_outline,
                      color: candidate.needsReview
                          ? Colors.amber.shade800
                          : Colors.indigo,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    candidate.officialName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(candidate.registrationNo),
                  trailing: candidate.needsReview
                      ? Tooltip(
                          message: 'Needs review',
                          child: Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.amber.shade800,
                          ),
                        )
                      : null,
                );
              },
            ),
          ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _clearSelection,
          icon: const Icon(Icons.upload_file),
          label: const Text('Upload Another PDF'),
        ),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SummaryChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 1.5;
    const dashLength = 6.0;
    const dashGap = 4.0;

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final nextDistance = (distance + dashLength).clamp(0.0, metric.length);
        canvas.drawPath(
          metric.extractPath(distance, nextDistance),
          paint,
        );
        distance += dashLength + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.radius != radius;
  }
}
