import 'package:material_ui/material_ui.dart';

import '../models/identity_models.dart';
import '../services/api_service.dart';
import '../services/identity_service.dart';
import 'identity_verification_camera_screen.dart';

class RegistrationLookupScreen extends StatefulWidget {
  final IdentityService identityService;
  final void Function(StudentLookupResult student)? onProceedToCamera;

  const RegistrationLookupScreen({
    super.key,
    required this.identityService,
    this.onProceedToCamera,
  });

  @override
  State<RegistrationLookupScreen> createState() =>
      _RegistrationLookupScreenState();
}

class _RegistrationLookupScreenState extends State<RegistrationLookupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _regNoController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;
  StudentLookupResult? _student;

  @override
  void dispose() {
    _regNoController.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _student = null;
    });

    try {
      final result = await widget.identityService.lookupRegistration(
        _regNoController.text,
      );
      if (!mounted) return;
      setState(() {
        _student = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred while looking up record.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _resetLookup() {
    setState(() {
      _student = null;
      _errorMessage = null;
      _regNoController.clear();
    });
  }

  void _proceedToCamera(StudentLookupResult student) {
    final callback = widget.onProceedToCamera;
    if (callback != null) {
      callback(student);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => IdentityVerificationCameraScreen(
          student: student,
          identityService: widget.identityService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final student = _student;

    return Scaffold(
      appBar: AppBar(title: const Text('Verify Student Identity')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                            'Registration Number is only used to locate your imported record. Identity is verified via live front-camera capture and liveness check against your official ID-card portrait.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: Colors.red.shade800,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(color: Colors.red.shade800),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _regNoController,
                        enabled: !_isLoading,
                        decoration: const InputDecoration(
                          labelText: 'Registration No.',
                          hintText: 'e.g. 2022331001',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (value) =>
                            (value == null || value.trim().isEmpty)
                                ? 'Enter your registration number'
                                : null,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _isLoading ? null : _lookup,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Look Up Record'),
                      ),
                    ],
                  ),
                ),
                if (student != null) ...[
                  const SizedBox(height: 24),
                  _buildStudentRecordCard(context, student),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStudentRecordCard(
    BuildContext context,
    StudentLookupResult student,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: colorScheme.primaryContainer,
                  child: Icon(Icons.person, color: colorScheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        student.officialName,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        student.registrationNo,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: _VerificationBadge(status: student.verificationStatus),
            ),
            const SizedBox(height: 16),
            if (student.isVerified)
              _buildStateBanner(
                backgroundColor: Colors.green.shade50,
                borderColor: Colors.green.shade200,
                foregroundColor: Colors.green.shade800,
                icon: Icons.check_circle_outline,
                message:
                    'Your identity is already verified. You can sign in and proceed to Face Enrollment.',
              )
            else if (student.isPendingReview)
              _buildStateBanner(
                backgroundColor: Colors.amber.shade50,
                borderColor: Colors.amber.shade200,
                foregroundColor: Colors.amber.shade900,
                icon: Icons.hourglass_top,
                message:
                    'Your verification is currently pending Teacher Review. Please contact your teacher.',
              )
            else if (student.requiresManualTeacherReview)
              _buildStateBanner(
                backgroundColor: Colors.amber.shade50,
                borderColor: Colors.amber.shade200,
                foregroundColor: Colors.amber.shade900,
                icon: Icons.warning_amber_rounded,
                message:
                    'No ID-card photo on file. ID-photo comparison is bypassed—please request manual Teacher Review before your account can be marked verified.',
              )
            else
              FilledButton.icon(
                onPressed: () => _proceedToCamera(student),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.face_retouching_natural),
                label: const Text('Continue to Live Camera Check'),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _resetLookup,
              icon: const Icon(Icons.search),
              label: const Text('Look Up Another Record'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStateBanner({
    required Color backgroundColor,
    required Color borderColor,
    required Color foregroundColor,
    required IconData icon,
    required String message,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foregroundColor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: foregroundColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _VerificationBadge extends StatelessWidget {
  final String status;

  const _VerificationBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final String label;
    final Color color;

    switch (status.toLowerCase()) {
      case 'verified':
        label = 'Verified';
        color = Colors.green.shade700;
      case 'pending_review':
        label = 'Pending Review';
        color = Colors.amber.shade800;
      case 'rejected':
        label = 'Rejected';
        color = Colors.red.shade700;
      case 'pending':
        label = 'Pending';
        color = Colors.grey.shade700;
      default:
        label = status;
        color = Colors.grey.shade700;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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
