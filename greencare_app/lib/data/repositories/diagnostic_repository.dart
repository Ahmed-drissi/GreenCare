import 'dart:async';
import 'dart:typed_data';

import '../../domain/models/diagnostic.dart';
import '../../domain/models/greenhouse.dart';
import '../services/backend_api_client.dart';
import '../services/plant_detector.dart';
import '../services/yolo_decoder.dart';

enum AnalysisStep { upload, detect, plan }

/// Frontend plant disease diagnostic repository running `plant_detector_int8.tflite`
/// directly on-device via LiteRT WASM (Web) or TFLite (Android/iOS).
class DiagnosticRepository {
  DiagnosticRepository({
    this.stepDelay = const Duration(milliseconds: 220),
    BackendApiClient? apiClient,
  }) : _api = apiClient;

  final Duration stepDelay;
  final BackendApiClient? _api;
  int _seq = 0;

  final List<LeafDiagnostic> _history = [];

  List<LeafDiagnostic> get history => List.unmodifiable(_history);

  Future<void> warmup() => PlantDetector.warmup();

  Future<LeafDiagnostic> analyse({
    required Uint8List imageBytes,
    required Zone zone,
    required void Function(AnalysisStep step) onStep,
    String lang = 'fr',
  }) async {
    onStep(AnalysisStep.upload);
    await Future<void>.delayed(stepDelay);

    onStep(AnalysisStep.detect);
    final outcome = await PlantDetector.detect(imageBytes);

    onStep(AnalysisStep.plan);
    await Future<void>.delayed(stepDelay);

    final detections = outcome.detections;
    final top = detections.isNotEmpty ? detections.first : null;
    final rawLabel = top?.label ?? 'No disease detected';
    final disease = top != null
        ? YoloDecoder.toLeafDisease(top.label)
        : LeafDisease.healthy;
    final confidence = top?.confidence ?? 1.0;
    final steps = top != null
        ? YoloDecoder.treatmentFor(top.label)
        : const [TreatmentStep.keep, TreatmentStep.monitor];

    List<String> llmSteps = const [];
    String? llmSummary;
    String? llmProvider;
    final api = _api;
    if (api != null && api.hasToken) {
      try {
        final plan = await api.fetchTreatmentPlan(
          diseaseLabel: rawLabel,
          confidence: confidence,
          isHealthy: top?.isHealthy ?? true,
          zoneId: zone.id,
          detections: detections
              .map(
                (d) => {
                  'label': d.label,
                  'confidence': d.confidence,
                  'is_healthy': d.isHealthy,
                },
              )
              .toList(),
          language: lang,
        );
        final rawSteps = plan['steps'];
        if (rawSteps is List) {
          llmSteps = rawSteps
              .map((s) => s.toString().trim())
              .where((s) => s.isNotEmpty)
              .toList();
        }
        final summary = plan['summary']?.toString().trim();
        if (summary != null && summary.isNotEmpty) {
          llmSummary = summary;
        }
        llmProvider = plan['provider']?.toString();
      } catch (_) {
        // Fall back to local TreatmentStep guidance when offline/unreachable.
      }
    }

    final result = LeafDiagnostic(
      id: 'diag-${_seq++}',
      disease: disease,
      confidence: confidence,
      steps: steps,
      analysedAt: DateTime.now(),
      imageSeed: imageBytes.lengthInBytes,
      rawLabel: rawLabel,
      detections: detections,
      imageBytes: imageBytes,
      imageWidth: outcome.imageWidth,
      imageHeight: outcome.imageHeight,
      modelName: outcome.modelName,
      zoneId: zone.id,
      species: zone.species,
      llmSteps: llmSteps,
      llmSummary: llmSummary,
      llmProvider: llmProvider,
    );
    _history.insert(0, result);

    if (api != null &&
        api.hasToken &&
        top != null &&
        !top.isHealthy) {
      unawaited(
        api
            .postAnomaly(
              zoneId: zone.id,
              plantId: 'mobile_scan',
              anomalyType: top.label,
              confidence: top.confidence,
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }

    return result;
  }
}
