import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../models/identity_models.dart';
import '../services/api_service.dart';
import '../services/identity_service.dart';

class IdentityVerificationCameraScreen extends StatefulWidget {
  final StudentLookupResult student;
  final IdentityService identityService;
  final int maxRetries;
  final Future<List<String>> Function()? testFrameCapture;
  final bool simulatePermissionDenied;

  const IdentityVerificationCameraScreen({
    super.key,
    required this.student,
    required this.identityService,
    this.maxRetries = 3,
    this.testFrameCapture,
    this.simulatePermissionDenied = false,
  });

  @override
  State<IdentityVerificationCameraScreen> createState() =>
      _IdentityVerificationCameraScreenState();
}

class _IdentityVerificationCameraScreenState
    extends State<IdentityVerificationCameraScreen>
    with WidgetsBindingObserver {
  static const List<String> _livenessPrompts = [
    'Look straight at the camera',
    'Blink naturally',
    'Turn your head slightly to the side',
  ];

  CameraController? _controller;
  bool _isCameraInitializing = true;
  bool _isCameraReady = false;
  bool _permissionDenied = false;
  String? _cameraErrorMessage;

  int _currentStep = 0;
  int _attempts = 0;
  final List<String> _capturedPaths = [];
  bool _isCapturing = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  IdentityVerificationResult? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    _deletePathsSilently(_capturedPaths);
    _capturedPaths.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.testFrameCapture != null || widget.simulatePermissionDenied) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      final controller = _controller;
      if (controller != null) {
        _controller = null;
        controller.dispose();
        if (mounted) {
          setState(() {
            _isCameraReady = false;
          });
        }
      }
    } else if (state == AppLifecycleState.resumed) {
      if (!_isCameraInitializing &&
          !_isSubmitting &&
          _result == null &&
          _controller == null) {
        _initializeCamera();
      }
    }
  }

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      await controller.dispose();
    }
  }

  Future<void> _initializeCamera() async {
    if (widget.simulatePermissionDenied) {
      if (!mounted) return;
      setState(() {
        _isCameraInitializing = false;
        _isCameraReady = false;
        _permissionDenied = true;
        _cameraErrorMessage =
            'Camera permission is required for live identity verification.';
      });
      return;
    }

    if (widget.testFrameCapture != null) {
      if (!mounted) return;
      setState(() {
        _isCameraInitializing = false;
        _isCameraReady = true;
        _permissionDenied = false;
        _cameraErrorMessage = null;
      });
      return;
    }

    setState(() {
      _isCameraInitializing = true;
      _isCameraReady = false;
      _permissionDenied = false;
      _cameraErrorMessage = null;
    });

    await _disposeController();

    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() {
          _permissionDenied = true;
          _cameraErrorMessage = 'No camera was found on this device.';
        });
        return;
      }

      final selectedCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _isCameraReady = true;
      });
    } on CameraException catch (e) {
      if (!mounted) return;
      final isDenied = e.code == 'CameraAccessDenied' ||
          e.code == 'CameraAccessDeniedWithoutPrompt' ||
          e.code == 'CameraAccessRestricted';
      setState(() {
        _permissionDenied = true;
        _cameraErrorMessage = isDenied
            ? 'Camera permission was denied. Enable Camera access in Android Settings to continue.'
            : (e.description ?? 'Camera is currently unavailable.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _permissionDenied = true;
        _cameraErrorMessage =
            'Could not initialize the camera. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isCameraInitializing = false;
        });
      }
    }
  }

  Future<void> _captureStep() async {
    if (_isCapturing || _isSubmitting || !_isCameraReady) return;

    setState(() {
      _isCapturing = true;
      _errorMessage = null;
    });

    try {
      final testCapture = widget.testFrameCapture;
      if (testCapture != null) {
        final frames = await testCapture();
        if (!mounted) return;
        if (frames.isEmpty) {
          setState(() {
            _isCapturing = false;
            _errorMessage = 'No camera frames were captured. Please try again.';
          });
          return;
        }
        _capturedPaths
          ..clear()
          ..addAll(frames);
        setState(() {
          _currentStep = _livenessPrompts.length - 1;
        });
        await _submitFrames();
        return;
      }

      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) {
        setState(() {
          _isCapturing = false;
          _errorMessage = 'Camera is not ready. Please retry.';
        });
        return;
      }

      final capturedFile = await controller.takePicture();
      if (!mounted) {
        _deletePathsSilently([capturedFile.path]);
        return;
      }

      _capturedPaths.add(capturedFile.path);
      if (_capturedPaths.length >= _livenessPrompts.length) {
        await _submitFrames();
      } else {
        setState(() {
          _currentStep = _capturedPaths.length;
          _isCapturing = false;
        });
      }
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = e.description ?? 'Failed to capture image.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = 'Failed to capture image. Please try again.';
      });
    }
  }

  Future<void> _submitFrames() async {
    final pathsToSubmit = List<String>.from(_capturedPaths);
    setState(() {
      _isCapturing = false;
      _isSubmitting = true;
      _errorMessage = null;
      _attempts += 1;
    });

    try {
      final result = await widget.identityService.verifyIdentity(
        registrationNo: widget.student.registrationNo,
        framePaths: pathsToSubmit,
        livenessPassed: true,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _currentStep = 0;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred during verification.';
        _currentStep = 0;
      });
    } finally {
      _deletePathsSilently(pathsToSubmit);
      _capturedPaths.clear();
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  void _deletePathsSilently(Iterable<String> paths) {
    for (final path in paths) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
        }
      } catch (_) {}
    }
  }

  void _resetForRetry() {
    _deletePathsSilently(_capturedPaths);
    _capturedPaths.clear();
    setState(() {
      _result = null;
      _currentStep = 0;
      _errorMessage = null;
    });
    if (_controller == null &&
        widget.testFrameCapture == null &&
        !widget.simulatePermissionDenied) {
      _initializeCamera();
    }
  }

  void _finishFlow() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Live Identity Verification')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final result = _result;
    if (result != null) {
      return _buildResultView(context, result);
    }

    if (_isCameraInitializing) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_permissionDenied) {
      return _buildPermissionDeniedView(context);
    }

    return _buildCameraCaptureView(context);
  }

  Widget _buildPermissionDeniedView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 16),
              Icon(
                Icons.no_photography_outlined,
                size: 64,
                color: colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'Camera Permission Required',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              if (_cameraErrorMessage != null) ...[
                Text(
                  _cameraErrorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.red.shade800),
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'To enable the camera, open Android Settings > Apps > ClassLens Student > Permissions > Camera, allow access, and then tap Retry Camera.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _initializeCamera,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry Camera'),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.support_agent,
                      color: Colors.amber.shade900,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Teacher Manual Fallback: If camera access is unavailable on your device, please contact your teacher to request manual Teacher Review.',
                        style: TextStyle(color: Colors.amber.shade900),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraCaptureView(BuildContext context) {
    final stepIndex = _currentStep.clamp(0, _livenessPrompts.length - 1);
    final stepNumber = stepIndex + 1;
    final attemptDisplay = (_attempts + 1).clamp(1, widget.maxRetries);
    final controller = _controller;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const CircleAvatar(child: Icon(Icons.person)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.student.officialName,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              widget.student.registrationNo,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Attempt $attemptDisplay of ${widget.maxRetries}',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Step $stepNumber/${_livenessPrompts.length}',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Expanded(
                    child: Text(
                      _livenessPrompts[stepIndex],
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: stepNumber / _livenessPrompts.length,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 14),
              if (_errorMessage != null) ...[
                _buildErrorBanner(_errorMessage!),
                const SizedBox(height: 12),
              ],
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 3 / 4,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (controller != null &&
                              controller.value.isInitialized)
                            CameraPreview(controller)
                          else
                            Container(
                              color: Colors.teal.shade900,
                              child: const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.camera_front,
                                      size: 48,
                                      color: Colors.white70,
                                    ),
                                    SizedBox(height: 8),
                                    Text(
                                      'Camera Preview',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          Center(
                            child: Container(
                              width: 170,
                              height: 220,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2.5,
                                ),
                                borderRadius: const BorderRadius.all(
                                  Radius.elliptical(85, 110),
                                ),
                              ),
                            ),
                          ),
                          if (_isSubmitting)
                            Container(
                              color: Colors.black.withValues(alpha: 0.65),
                              child: const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Colors.white,
                                    ),
                                    SizedBox(height: 12),
                                    Padding(
                                      padding:
                                          EdgeInsets.symmetric(horizontal: 16),
                                      child: Text(
                                        'Verifying identity against ID photo...',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: (_isCapturing || _isSubmitting || !_isCameraReady)
                    ? null
                    : _captureStep,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                icon: (_isCapturing || _isSubmitting)
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.camera_alt),
                label: Text('Capture Step $stepNumber/${_livenessPrompts.length}'),
              ),
              if (_errorMessage != null && !_isSubmitting) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _resetForRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultView(
    BuildContext context,
    IdentityVerificationResult result,
  ) {
    final remaining = (widget.maxRetries - _attempts).clamp(0, widget.maxRetries);
    final limitReached = _attempts >= widget.maxRetries;

    final IconData icon;
    final Color color;
    final String title;

    if (result.isVerified) {
      icon = Icons.check_circle_outline;
      color = Colors.green.shade700;
      title = 'Identity Verified';
    } else if (result.isPendingReview) {
      icon = Icons.hourglass_top;
      color = Colors.amber.shade800;
      title = 'Sent for Teacher Review';
    } else {
      icon = Icons.cancel_outlined;
      color = Colors.red.shade700;
      title = 'Verification Rejected';
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(icon, size: 64, color: color),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                  ),
                  const SizedBox(height: 10),
                  if (result.isVerified && result.similarityScore != null) ...[
                    Text(
                      'Match score: ${(result.similarityScore! * 100).round()}%',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    result.detail,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (result.isPendingReview) ...[
                    const SizedBox(height: 12),
                    Text(
                      'A teacher will review your submission manually before your account can be verified.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (result.isRejected) ...[
                    const SizedBox(height: 12),
                    Text(
                      '$remaining ${remaining == 1 ? 'attempt' : 'attempts'} remaining',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    if (limitReached) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.amber.shade200),
                        ),
                        child: Text(
                          'Retry Limit Reached: You have used all ${widget.maxRetries} verification attempts. Please request manual Teacher Review.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.amber.shade900),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  if (result.isVerified)
                    FilledButton(
                      onPressed: _finishFlow,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Back to Sign In'),
                    )
                  else if (result.isPendingReview)
                    FilledButton(
                      onPressed: _finishFlow,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Done'),
                    )
                  else if (!limitReached)
                    FilledButton.icon(
                      onPressed: _resetForRetry,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try Again'),
                    )
                  else
                    OutlinedButton(
                      onPressed: _finishFlow,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Done'),
                    ),
                ],
              ),
            ),
          ),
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
