import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../models/face_enrollment_models.dart';
import '../services/api_service.dart';
import '../services/face_enrollment_service.dart';

class FaceEnrollmentScreen extends StatefulWidget {
  final FaceEnrollmentService faceEnrollmentService;
  final Future<List<String>> Function()? testFrameCapture;
  final bool simulatePermissionDenied;

  const FaceEnrollmentScreen({
    super.key,
    required this.faceEnrollmentService,
    this.testFrameCapture,
    this.simulatePermissionDenied = false,
  });

  @override
  State<FaceEnrollmentScreen> createState() => _FaceEnrollmentScreenState();
}

class _FaceEnrollmentScreenState extends State<FaceEnrollmentScreen>
    with WidgetsBindingObserver {
  static const List<String> _poses = [
    'Look straight at the camera',
    'Turn your head slightly left',
    'Turn your head slightly right',
    'Tilt your chin slightly up',
    'Blink naturally and look straight',
    'Hold steady — final straight pose',
  ];

  CameraController? _controller;
  bool _isCameraInitializing = true;
  bool _isCameraReady = false;
  bool _permissionDenied = false;
  String? _cameraErrorMessage;

  int _currentPose = 0;
  final List<String> _capturedPaths = [];
  bool _isCapturing = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  FaceEnrollmentResult? _result;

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
            'Camera permission is required for live face enrollment.';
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

  Future<void> _capturePose() async {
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
        _deletePathsSilently(_capturedPaths);
        _capturedPaths
          ..clear()
          ..addAll(frames);
        setState(() {
          _currentPose = _poses.length - 1;
        });
        await _submitEnrollment();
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
      if (_capturedPaths.length >= _poses.length) {
        await _submitEnrollment();
      } else {
        setState(() {
          _currentPose = _capturedPaths.length;
          _isCapturing = false;
        });
      }
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = e.description ?? 'Failed to capture pose image.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _errorMessage = 'Failed to capture pose image. Please try again.';
      });
    }
  }

  Future<void> _submitEnrollment() async {
    final pathsToSubmit = List<String>.from(_capturedPaths);
    setState(() {
      _isCapturing = false;
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.faceEnrollmentService.enrollFace(
        framePaths: pathsToSubmit,
      );
      if (!mounted) return;
      if (result.enrolled) {
        setState(() {
          _result = result;
        });
      } else {
        setState(() {
          _errorMessage =
              'Enrollment could not be completed. Please try again in better lighting.';
          _currentPose = 0;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _currentPose = 0;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred during face enrollment.';
        _currentPose = 0;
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

  void _restartCapture() {
    _deletePathsSilently(_capturedPaths);
    _capturedPaths.clear();
    setState(() {
      _currentPose = 0;
      _errorMessage = null;
      _result = null;
    });
    if (_controller == null &&
        widget.testFrameCapture == null &&
        !widget.simulatePermissionDenied) {
      _initializeCamera();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Face Enrollment')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final result = _result;
    if (result != null && result.enrolled) {
      return _buildSuccessView(context, result);
    }

    if (_isCameraInitializing) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_permissionDenied) {
      return _buildPermissionDeniedView(context);
    }

    return _buildCaptureView(context);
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaptureView(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final poseIndex = _currentPose.clamp(0, _poses.length - 1);
    final poseNumber = poseIndex + 1;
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
                color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.light_mode_outlined,
                          color: colorScheme.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Ensure good lighting, center your face in the oval, and hold steady for each pose.',
                          style: Theme.of(context).textTheme.bodySmall,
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
                    'Pose $poseNumber of ${_poses.length}',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _poses[poseIndex],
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
                value: poseNumber / _poses.length,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 14),
              if (_errorMessage != null) ...[
                _buildErrorBanner(_errorMessage!),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _isSubmitting ? null : _restartCapture,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try Again'),
                ),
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
                                        'Selecting best frames & generating face template...',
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
                    : _capturePose,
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
                label: Text('Capture Pose $poseNumber/${_poses.length}'),
              ),
              if (_capturedPaths.isNotEmpty && !_isSubmitting) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _restartCapture,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Restart'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessView(
    BuildContext context,
    FaceEnrollmentResult result,
  ) {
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
                  Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: Colors.green.shade700,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Face Enrollment Complete',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Colors.green.shade700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${result.selectedFrames} quality frames selected',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Model: ${result.modelVersion}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You are now ready for live QR + face attendance.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: FilledButton.styleFrom(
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
