import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';

import '../models/identity_models.dart';
import '../services/api_service.dart';
import '../services/identity_service.dart';
import '../services/liveness_state_machine.dart';

class IdentityVerificationCameraScreen extends StatefulWidget {
  final StudentLookupResult student;
  final IdentityService identityService;
  final int maxRetries;
  final Future<List<String>> Function()? testFrameCapture;
  final bool simulatePermissionDenied;
  final Duration fallbackDelay;

  const IdentityVerificationCameraScreen({
    super.key,
    required this.student,
    required this.identityService,
    this.maxRetries = 3,
    this.testFrameCapture,
    this.simulatePermissionDenied = false,
    this.fallbackDelay = const Duration(seconds: 25),
  });

  @override
  State<IdentityVerificationCameraScreen> createState() =>
      _IdentityVerificationCameraScreenState();
}

class _IdentityVerificationCameraScreenState
    extends State<IdentityVerificationCameraScreen>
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
  bool _showFallbackButton = false;
  Timer? _fallbackTimer;
  Timer? _pulseTimer;

  int _attempts = 0;
  final List<String> _capturedPaths = [];
  bool _isSubmitting = false;
  String? _errorMessage;
  IdentityVerificationResult? _result;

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
    _cancelTimers();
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

  void _cancelTimers() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
  }

  void _startFallbackTimer() {
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer(widget.fallbackDelay, () {
      if (mounted && _result == null && !_isSubmitting) {
        setState(() => _showFallbackButton = true);
      }
    });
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
      _startFallbackTimer();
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
      _startFallbackTimer();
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
        // Front camera yaw sign normalization: positive = user turns left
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

      if (update.shouldCapture) {
        await _captureAndMaybeAdvance(allCompleted: update.allCompleted);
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

  Future<void> _captureAndMaybeAdvance({required bool allCompleted}) async {
    await _stopStream();
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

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

    if (allCompleted) {
      await _submitFrames(livenessPassed: true);
    } else if (mounted && _result == null && !_isSubmitting) {
      await _startStream();
    }
  }

  Future<void> _submitFallbackTeacherReview() async {
    if (_isSubmitting) return;
    await _stopStream();

    final testCapture = widget.testFrameCapture;
    if (testCapture != null) {
      final frames = await testCapture();
      if (!mounted) return;
      _capturedPaths
        ..clear()
        ..add(frames.first);
    } else if (_capturedPaths.isEmpty &&
        _controller != null &&
        _controller!.value.isInitialized) {
      try {
        final file = await _controller!.takePicture();
        if (mounted) _capturedPaths.add(file.path);
      } catch (_) {}
    }

    await _submitFrames(livenessPassed: false);
  }

  Future<void> _submitFrames({required bool livenessPassed}) async {
    final pathsToSubmit = List<String>.from(_capturedPaths);
    _fallbackTimer?.cancel();
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
      _attempts += 1;
    });

    try {
      final result = await widget.identityService.verifyIdentity(
        registrationNo: widget.student.registrationNo,
        framePaths: pathsToSubmit,
        livenessPassed: livenessPassed,
      );
      if (!mounted) return;
      setState(() => _result = result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _liveness.reset();
        _ringState = LivenessRingState.warning;
        _statusMessage = 'Look straight at the camera';
      });
      await _startStream();
      _startFallbackTimer();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unexpected error occurred during verification.';
        _liveness.reset();
        _ringState = LivenessRingState.warning;
        _statusMessage = 'Look straight at the camera';
      });
      await _startStream();
      _startFallbackTimer();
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

  Future<void> _resetSequence() async {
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
      _showFallbackButton = false;
      _showStepPulse = false;
    });
    if (widget.testFrameCapture == null && !widget.simulatePermissionDenied) {
      if (_controller == null) {
        await _initializeCamera();
      } else {
        await _startStream();
        _startFallbackTimer();
      }
    } else {
      _startFallbackTimer();
    }
  }

  void _finishFlow() {
    Navigator.of(context).popUntil((route) => route.isFirst);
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
        title: const Text('Live Identity Verification'),
        actions: [
          if (_result == null && _isCameraReady && !_isSubmitting)
            IconButton(
              onPressed: _resetSequence,
              icon: const Icon(Icons.refresh),
              tooltip: 'Restart liveness check',
            ),
        ],
      ),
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
    final completed = _liveness.completedSteps;
    final stepDisplay = (completed + 1).clamp(1, 4);
    final attemptDisplay = (_attempts + 1).clamp(1, widget.maxRetries);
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
              const SizedBox(height: 14),
              Text(
                'Follow the prompts above — frames are captured automatically.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_showFallbackButton && !_isSubmitting) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _submitFallbackTeacherReview,
                  icon: const Icon(Icons.support_agent),
                  label: const Text('Having trouble? Request Teacher Review'),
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
                      onPressed: _resetSequence,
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
