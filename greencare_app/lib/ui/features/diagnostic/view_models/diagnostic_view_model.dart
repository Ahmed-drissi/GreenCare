import 'package:flutter/foundation.dart';

import '../../../../data/repositories/diagnostic_repository.dart';
import '../../../../data/repositories/greenhouse_repository.dart';
import '../../../../domain/models/diagnostic.dart';
import '../../../../domain/models/greenhouse.dart';

/// State & commands for on-device leaf disease diagnostics using
/// `plant_detector_int8.tflite` (photo upload or single camera snapshot).
class DiagnosticViewModel extends ChangeNotifier {
  DiagnosticViewModel({
    required DiagnosticRepository diagnosticRepository,
    required GreenhouseRepository greenhouseRepository,
  })  : _repo = diagnosticRepository,
        _greenhouse = greenhouseRepository;

  final DiagnosticRepository _repo;
  final GreenhouseRepository _greenhouse;

  bool _isAnalysing = false;
  bool get isAnalysing => _isAnalysing;

  bool _modelReady = false;
  bool get modelReady => _modelReady;

  AnalysisStep? _currentStep;
  AnalysisStep? get currentStep => _currentStep;

  LeafDiagnostic? _currentResult;
  LeafDiagnostic? get currentResult => _currentResult;

  Uint8List? _previewBytes;
  Uint8List? get previewBytes => _previewBytes ?? _currentResult?.imageBytes;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool _adjustmentsApplied = false;
  bool get adjustmentsApplied => _adjustmentsApplied;

  List<LeafDiagnostic> get history => _repo.history;

  bool _disposed = false;
  bool _warmupStarted = false;

  Future<void> ensureWarmedUp() async {
    if (_warmupStarted) return;
    _warmupStarted = true;
    try {
      await _repo.warmup();
      if (!_disposed) {
        _modelReady = true;
        _notify();
      }
    } catch (_) {
      // Model will retry warmup lazily on first scan.
      _warmupStarted = false;
    }
  }

  Future<void> analyseImage(
    Uint8List imageBytes, {
    required Zone zone,
    String lang = 'fr',
  }) async {
    if (_isAnalysing) return;
    _previewBytes = imageBytes;
    _errorMessage = null;
    _isAnalysing = true;
    _adjustmentsApplied = false;
    _currentStep = AnalysisStep.upload;
    _notify();

    try {
      final result = await _repo.analyse(
        imageBytes: imageBytes,
        zone: zone,
        lang: lang,
        onStep: (step) {
          _currentStep = step;
          _notify();
        },
      );
      if (_disposed) return;
      _modelReady = true;
      _currentResult = result;
    } catch (err) {
      if (_disposed) return;
      _errorMessage = err.toString();
    } finally {
      if (!_disposed) {
        _isAnalysing = false;
        _currentStep = null;
        _notify();
      }
    }
  }

  /// Applies recommended climate adjustments (auto vents on) to reduce humidity.
  void applyClimateAdjustments() {
    _greenhouse.setActuatorAuto(ActuatorType.vents, true);
    _greenhouse.setActuatorOn(ActuatorType.vents, true);
    _adjustmentsApplied = true;
    _notify();
  }

  void clearCurrentResult() {
    _currentResult = null;
    _previewBytes = null;
    _errorMessage = null;
    _adjustmentsApplied = false;
    _notify();
  }

  void selectHistoryItem(LeafDiagnostic item) {
    _currentResult = item;
    _previewBytes = item.imageBytes;
    _errorMessage = null;
    _adjustmentsApplied = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
