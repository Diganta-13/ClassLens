enum LivenessStep {
  lookStraight,
  blink,
  turnLeft,
  turnRight,
  completed,
}

enum LivenessRingState {
  neutral,
  aligned,
  warning,
  success,
}

class DetectedFaceFrame {
  final int faceCount;
  final double centerX; // normalized 0..1
  final double centerY; // normalized 0..1
  final double headEulerAngleY; // positive = left turn (front-camera normalized)
  final double leftEyeOpenProb;
  final double rightEyeOpenProb;
  final DateTime timestamp;

  const DetectedFaceFrame({
    required this.faceCount,
    this.centerX = 0.5,
    this.centerY = 0.5,
    this.headEulerAngleY = 0.0,
    this.leftEyeOpenProb = 1.0,
    this.rightEyeOpenProb = 1.0,
    required this.timestamp,
  });
}

class LivenessUpdate {
  final LivenessStep step;
  final LivenessRingState ringState;
  final String statusMessage;
  final bool shouldCapture;
  final bool stepJustCompleted;
  final bool allCompleted;
  final int completedSteps;

  const LivenessUpdate({
    required this.step,
    required this.ringState,
    required this.statusMessage,
    this.shouldCapture = false,
    this.stepJustCompleted = false,
    this.allCompleted = false,
    this.completedSteps = 0,
  });
}

class LivenessStateMachine {
  static const Duration holdStraightDuration = Duration(milliseconds: 500);
  static const double eyeOpenThreshold = 0.6;
  static const double eyeClosedThreshold = 0.25;
  static const double straightYawLimit = 12.0;
  static const double turnYawThreshold = 15.0;

  LivenessStep _step = LivenessStep.lookStraight;
  DateTime? _straightHoldStart;
  bool _blinkSawOpen = false;
  bool _blinkSawClosed = false;

  LivenessStep get currentStep => _step;

  int get completedSteps {
    switch (_step) {
      case LivenessStep.lookStraight:
        return 0;
      case LivenessStep.blink:
        return 1;
      case LivenessStep.turnLeft:
        return 2;
      case LivenessStep.turnRight:
        return 3;
      case LivenessStep.completed:
        return 4;
    }
  }

  static String promptForStep(LivenessStep step) {
    switch (step) {
      case LivenessStep.lookStraight:
        return 'Look straight at the camera';
      case LivenessStep.blink:
        return 'Blink both eyes';
      case LivenessStep.turnLeft:
        return 'Turn head slightly left';
      case LivenessStep.turnRight:
        return 'Turn head slightly right';
      case LivenessStep.completed:
        return 'Liveness check complete';
    }
  }

  void reset() {
    _step = LivenessStep.lookStraight;
    _straightHoldStart = null;
    _blinkSawOpen = false;
    _blinkSawClosed = false;
  }

  LivenessUpdate processFrame(DetectedFaceFrame frame) {
    if (_step == LivenessStep.completed) {
      return const LivenessUpdate(
        step: LivenessStep.completed,
        ringState: LivenessRingState.success,
        statusMessage: 'Liveness check complete',
        allCompleted: true,
        completedSteps: 4,
      );
    }

    if (frame.faceCount == 0) {
      _straightHoldStart = null;
      return LivenessUpdate(
        step: _step,
        ringState: LivenessRingState.warning,
        statusMessage: 'Center your face in the frame',
        completedSteps: completedSteps,
      );
    }

    if (frame.faceCount > 1) {
      _straightHoldStart = null;
      return LivenessUpdate(
        step: _step,
        ringState: LivenessRingState.warning,
        statusMessage: 'Only one face allowed',
        completedSteps: completedSteps,
      );
    }

    final centered = frame.centerX >= 0.20 &&
        frame.centerX <= 0.80 &&
        frame.centerY >= 0.15 &&
        frame.centerY <= 0.85;
    if (!centered) {
      _straightHoldStart = null;
      return LivenessUpdate(
        step: _step,
        ringState: LivenessRingState.warning,
        statusMessage: 'Center your face in the oval',
        completedSteps: completedSteps,
      );
    }

    final bothOpen = frame.leftEyeOpenProb > eyeOpenThreshold &&
        frame.rightEyeOpenProb > eyeOpenThreshold;
    final bothClosed = frame.leftEyeOpenProb < eyeClosedThreshold &&
        frame.rightEyeOpenProb < eyeClosedThreshold;

    switch (_step) {
      case LivenessStep.lookStraight:
        if (frame.headEulerAngleY.abs() < straightYawLimit && bothOpen) {
          _straightHoldStart ??= frame.timestamp;
          if (frame.timestamp.difference(_straightHoldStart!) >=
              holdStraightDuration) {
            _step = LivenessStep.blink;
            _straightHoldStart = null;
            return const LivenessUpdate(
              step: LivenessStep.blink,
              ringState: LivenessRingState.success,
              statusMessage: 'Great! Now blink both eyes',
              shouldCapture: true,
              stepJustCompleted: true,
              completedSteps: 1,
            );
          }
          return const LivenessUpdate(
            step: LivenessStep.lookStraight,
            ringState: LivenessRingState.aligned,
            statusMessage: 'Hold still...',
            completedSteps: 0,
          );
        }
        _straightHoldStart = null;
        return const LivenessUpdate(
          step: LivenessStep.lookStraight,
          ringState: LivenessRingState.neutral,
          statusMessage: 'Look straight at the camera',
          completedSteps: 0,
        );

      case LivenessStep.blink:
        if (!_blinkSawOpen && bothOpen) {
          _blinkSawOpen = true;
          return const LivenessUpdate(
            step: LivenessStep.blink,
            ringState: LivenessRingState.aligned,
            statusMessage: 'Now blink both eyes',
            completedSteps: 1,
          );
        }
        if (_blinkSawOpen && !_blinkSawClosed && bothClosed) {
          _blinkSawClosed = true;
          return const LivenessUpdate(
            step: LivenessStep.blink,
            ringState: LivenessRingState.aligned,
            statusMessage: 'Open your eyes...',
            completedSteps: 1,
          );
        }
        if (_blinkSawOpen && _blinkSawClosed && bothOpen) {
          _step = LivenessStep.turnLeft;
          _blinkSawOpen = false;
          _blinkSawClosed = false;
          return const LivenessUpdate(
            step: LivenessStep.turnLeft,
            ringState: LivenessRingState.success,
            statusMessage: 'Great! Now turn head slightly left',
            stepJustCompleted: true,
            completedSteps: 2,
          );
        }
        return const LivenessUpdate(
          step: LivenessStep.blink,
          ringState: LivenessRingState.neutral,
          statusMessage: 'Blink both eyes',
          completedSteps: 1,
        );

      case LivenessStep.turnLeft:
        if (frame.headEulerAngleY > turnYawThreshold) {
          _step = LivenessStep.turnRight;
          return const LivenessUpdate(
            step: LivenessStep.turnRight,
            ringState: LivenessRingState.success,
            statusMessage: 'Great! Now turn head slightly right',
            shouldCapture: true,
            stepJustCompleted: true,
            completedSteps: 3,
          );
        }
        return const LivenessUpdate(
          step: LivenessStep.turnLeft,
          ringState: LivenessRingState.neutral,
          statusMessage: 'Turn head slightly left',
          completedSteps: 2,
        );

      case LivenessStep.turnRight:
        if (frame.headEulerAngleY < -turnYawThreshold) {
          _step = LivenessStep.completed;
          return const LivenessUpdate(
            step: LivenessStep.completed,
            ringState: LivenessRingState.success,
            statusMessage: 'Verifying identity...',
            shouldCapture: true,
            stepJustCompleted: true,
            allCompleted: true,
            completedSteps: 4,
          );
        }
        return const LivenessUpdate(
          step: LivenessStep.turnRight,
          ringState: LivenessRingState.neutral,
          statusMessage: 'Turn head slightly right',
          completedSteps: 3,
        );

      case LivenessStep.completed:
        return const LivenessUpdate(
          step: LivenessStep.completed,
          ringState: LivenessRingState.success,
          statusMessage: 'Liveness check complete',
          allCompleted: true,
          completedSteps: 4,
        );
    }
  }
}
