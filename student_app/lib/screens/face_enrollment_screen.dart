import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';

import '../models/face_enrollment_models.dart';
import '../services/api_service.dart';
import '../services/face_enrollment_service.dart';
import '../services/liveness_state_machine.dart';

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
  final LivenessStateMachine _liveness = LivenessStateMachine();
  FaceDetector? _faceDetector;

  CameraController? _controller;
  CameraDescription? _cameraDescription;
  bool _isCameraInitializing = true;
  bool _isCameraReady = false;
  bool _isStreaming = false;
  bool _isProcessingFrame = false;
  bool _permissionDenied = false;
  String? _cameraErrorMessage;

  LivenessRingState _ringState = LivenessRingState.neutral;
  String _statusMessage = 'Look straight at the camera';
  bool _showStepPulse = false;
  Timer? _pulseTimer;

  final List<String> _capturedPaths = [];
  bool _isSubmitting = false;
  String? _errorMessage;
  FaceEnrollmentResult? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.testFrameCapture == null && !widget.simulatePermissionDenied) {
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          enableLandmarks: true,
          enableTracking: true,
          performanceMode: FaceDetectorMode.fast,
        ),
      );
    }
    _initializeCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _stopImageStreamSync();
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    _faceDetector?.close();
    _faceDetector = null;
    _deletePathsSilently(_capturedPaths);
    _capturedPaths.clear();
    super.dispose();
  }

  void _stopImageStreamSync() {
    if (_isStreaming && _controller != null) {
      _isStreaming = false;
      try {
        _controller!.stopImageStream();
      } catch (_) {}
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.testFrameCapture != null || widget.simulatePermissionDenied) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      _stopImageStreamSync();
      final controller = _controller;
      if (controller != null) {
        _controller = null;
        controller.dispose();
        if (mounted) {
          setState(() => _isCameraReady = false);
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
    if (_isStreaming && _controller != null) {
      _isStreaming = false;
      try {
        await _controller!.stopImageStream();
      } catch (_) {}
    }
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
      _cameraDescription = selectedCamera;

      final controller = CameraController(
        selectedCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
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
      await _startStream();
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
        setState(() => _isCameraInitializing = false);
      }
    }
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isStreaming ||
        _isSubmitting ||
        _result != null) {
      return;
    }
    _isStreaming = true;
    try {
      await controller.startImageStream(_onCameraFrame);
    } catch (_) {
      _isStreaming = false;
    }
  }

  Future<void> _stopStream() async {
    final controller = _controller;
    if (controller == null || !_isStreaming) return;
    _isStreaming = false;
    try {
      await controller.stopImageStream();
    } catch (_) {}
  }

  InputImage? _toInputImage(CameraImage image) {
    final description = _cameraDescription;
    if (description == null) return null;

    final rotation =
        InputImageRotationValue.fromRawValue(description.sensorOrientation);
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null) return null;

    if (image.planes.isEmpty) return null;
    final plane = image.planes.first;

    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _onCameraFrame(CameraImage image) async {
    if (_isProcessingFrame || _isSubmitting || _result != null) return;
    final detector = _faceDetector;
    if (detector == null) return;

    _isProcessingFrame = true;
    try {
      final inputImage = _toInputImage(image);
      if (inputImage == null) return;

      final faces = await detector.processImage(inputImage);
      if (!mounted || _isSubmitting || _result != null) return;

      DetectedFaceFrame frame;
      if (faces.isEmpty) {
        frame = DetectedFaceFrame(faceCount: 0, timestamp: DateTime.now());
      } else if (faces.length > 1) {
        frame = DetectedFaceFrame(
          faceCount: faces.length,
          timestamp: DateTime.now(),
        );
      } else {
        final face = faces.first;
        final box = face.boundingBox;
        final rawW = inputImage.metadata?.size.width ?? 1.0;
        final rawH = inputImage.metadata?.size.height ?? 1.0;
        final cx = (box.center.dx / rawW).clamp(0.0, 1.0);
        final cy = (box.center.dy / rawH).clamp(0.0, 1.0);
        final yaw = face.headEulerAngleY ?? 0.0;
        final leftEye = face.leftEyeOpenProbability ?? 1.0;
        final rightEye = face.rightEyeOpenProbability ?? 1.0;

        frame = DetectedFaceFrame(
          faceCount: 1,
          centerX: cx,
          centerY: cy,
          headEulerAngleY: yaw,
          leftEyeOpenProb: leftEye,
          rightEyeOpenProb: rightEye,
          timestamp: DateTime.now(),
        );
      }

      final update = _liveness.processFrame(frame);
      if (!mounted) return;

      if (update.stepJustCompleted) {
        HapticFeedback.lightImpact();
        _triggerStepPulse();
      }

      setState(() {
        _ringState = update.ringState;
        _statusMessage = update.statusMessage;
      });

      // Capture 6 diverse frames across the 4 steps:
      // Step 1 (lookStraight): 2 frames (~250ms apart)
      // Step 2 (blink): 1 frame (eyes open again)
      // Step 3 (turnLeft): 1 frame
      // Step 4 (turnRight): 2 frames (~200ms apart), then auto-submit
      if (update.stepJustCompleted) {
        final int framesToCapture;
        final Duration gap;
        if (update.completedSteps == 1) {
          framesToCapture = 2;
          gap = const Duration(milliseconds: 250);
        } else if (update.completedSteps == 4) {
          framesToCapture = 2;
          gap = const Duration(milliseconds: 200);
        } else {
          framesToCapture = 1;
          gap = Duration.zero;
        }
        await _captureFrames(
          count: framesToCapture,
          gap: gap,
          allCompleted: update.allCompleted,
        );
      }
    } catch (_) {
      // Drop malformed frame without interrupting stream
    } finally {
      _isProcessingFrame = false;
    }
  }

  void _triggerStepPulse() {
    _pulseTimer?.cancel();
    setState(() => _showStepPulse = true);
    _pulseTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() => _showStepPulse = false);
      }
    });
  }

  Future<void> _captureFrames({
    required int count,
    required Duration gap,
    required bool allCompleted,
  }) async {
    await _stopStream();
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    for (var i = 0; i < count; i++) {
      if (!mounted) return;
      try {
        final file = await controller.takePicture();
        if (!mounted) {
          _deletePathsSilently([file.path]);
          return;
        }
        _capturedPaths.add(file.path);
      } catch (_) {
        // Continue safely if a single frame fails
      }
      if (i < count - 1 && gap > Duration.zero) {
        await Future<void>.delayed(gap);
      }
    }

    if (allCompleted) {
      await _submitEnrollment();
    } else if (mounted && _result == null && !_isSubmitting) {
      await _startStream();
    }
  }

  Future<void> _submitEnrollment() async {
    final pathsToSubmit = List<String>.from(_capturedPaths);
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.faceEnrollmentService.enrollFace(
        framePaths: pathsToSubmit,
      );
      if (!mounted) return;
      if (result.enrolled) {
        setState(() => _result = result);
      } else {
        setState(() {
          _errorMessage =
              'Enrollment could not be completed. Please try again in better lighting.';
          _liveness.reset();
          _ringState = LivenessRingState.warning;
          _statusMessage = 'Look straight at the camera';
        });
        await _startStream();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _liveness.reset();
        _ringState = LivenessRingState.warning;
        _statusMessage = 'Look straight at the camera';
      });
      await _startStream();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred during face enrollment.';
        _liveness.reset();
        _ringState = LivenessRingState.warning;
        _statusMessage = 'Look straight at the camera';
      });
      await _startStream();
    } finally {
      _deletePathsSilently(pathsToSubmit);
      _capturedPaths.clear();
      if (mounted) {
        setState(() => _isSubmitting = false);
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

  Future<void> _restartCapture() async {
    await _stopStream();
    _deletePathsSilently(_capturedPaths);
    _capturedPaths.clear();
    _liveness.reset();
    if (!mounted) return;
    setState(() {
      _result = null;
      _ringState = LivenessRingState.neutral;
      _statusMessage = 'Look straight at the camera';
      _errorMessage = null;
      _showStepPulse = false;
    });
    if (widget.testFrameCapture == null && !widget.simulatePermissionDenied) {
      if (_controller == null) {
        await _initializeCamera();
      } else {
        await _startStream();
      }
    }
  }

  Color _ringColor() {
    switch (_ringState) {
      case LivenessRingState.aligned:
        return Colors.tealAccent.shade400;
      case LivenessRingState.success:
        return Colors.greenAccent.shade400;
      case LivenessRingState.warning:
        return Colors.amberAccent.shade400;
      case LivenessRingState.neutral:
        return Colors.white;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Face Enrollment'),
        actions: [
          if (_result == null && _isCameraReady && !_isSubmitting)
            IconButton(
              onPressed: _restartCapture,
              icon: const Icon(Icons.refresh),
              tooltip: 'Restart enrollment',
            ),
        ],
      ),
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
    final completed = _liveness.completedSteps;
    final stepDisplay = (completed + 1).clamp(1, 4);
    final controller = _controller;
    final ringColor = _ringColor();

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
                          'Ensure good lighting, center your face in the oval, and follow each prompt.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: List.generate(4, (idx) {
                  final done = idx < completed;
                  final active = idx == completed;
                  return Expanded(
                    child: Container(
                      height: 6,
                      margin: EdgeInsets.only(right: idx < 3 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: done
                            ? Colors.teal
                            : active
                                ? Colors.teal.shade200
                                : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Step $stepDisplay/4',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Expanded(
                    child: Text(
                      LivenessStateMachine.promptForStep(_liveness.currentStep),
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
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
                    borderRadius: BorderRadius.circular(18),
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
                                child: Icon(
                                  Icons.camera_front,
                                  size: 48,
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                          CustomPaint(
                            painter: _KycOvalOverlayPainter(
                              ringColor: ringColor,
                            ),
                          ),
                          if (_showStepPulse)
                            const Center(
                              child: Icon(
                                Icons.check_circle,
                                color: Colors.greenAccent,
                                size: 64,
                              ),
                            ),
                          Positioned(
                            left: 16,
                            right: 16,
                            bottom: 14,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: ringColor.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  _statusMessage,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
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
              const SizedBox(height: 14),
              Text(
                'Follow the 4 prompts above — 6 frames are captured automatically.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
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

class _KycOvalOverlayPainter extends CustomPainter {
  final Color ringColor;

  _KycOvalOverlayPainter({required this.ringColor});

  @override
  void paint(Canvas canvas, Size size) {
    final ovalRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.45),
      width: size.width * 0.62,
      height: size.height * 0.62,
    );

    final maskPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(ovalRect)
      ..fillType = PathFillType.evenOdd;

    final maskPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.48)
      ..style = PaintingStyle.fill;
    canvas.drawPath(maskPath, maskPaint);

    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    canvas.drawOval(ovalRect, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _KycOvalOverlayPainter oldDelegate) {
    return oldDelegate.ringColor != ringColor;
  }
}
