import 'dart:typed_data';

import 'greenhouse.dart';

enum LeafDisease { mildew, earlyBlight, healthy }

enum TreatmentStep { isolate, humidity, foliar, remove, copper, monitor, keep }

/// Normalized bounding box `[0..1]` produced by `plant_detector_int8.tflite`.
class DetectionBox {
  const DetectionBox({
    required this.label,
    required this.confidence,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.isHealthy,
  });

  final String label;
  final double confidence;
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final bool isHealthy;
}

/// Result of a leaf vision analysis + agronomist treatment plan (US #33).
class LeafDiagnostic {
  const LeafDiagnostic({
    required this.id,
    required this.disease,
    required this.confidence,
    required this.steps,
    required this.analysedAt,
    required this.imageSeed,
    this.rawLabel = '',
    this.detections = const [],
    this.imageBytes,
    this.imageWidth,
    this.imageHeight,
    this.modelName = 'plant_detector_int8.tflite',
    this.zoneId,
    this.species,
    this.llmSteps = const [],
    this.llmSummary,
    this.llmProvider,
  });

  final String id;
  final LeafDisease disease;

  /// 0-1 model confidence.
  final double confidence;
  final List<TreatmentStep> steps;
  final DateTime analysedAt;

  /// Seed used to paint the fallback botanical leaf illustration when no photo bytes exist.
  final int imageSeed;

  /// Exact class name predicted by `plant_detector_int8.tflite` (e.g. `Tomato Early blight leaf`).
  final String rawLabel;

  /// All NMS-filtered detections from `plant_detector_int8.tflite`.
  final List<DetectionBox> detections;

  /// Original captured or uploaded photo bytes.
  final Uint8List? imageBytes;
  final int? imageWidth;
  final int? imageHeight;
  final String modelName;

  final String? zoneId;
  final PlantSpecies? species;
  final List<String> llmSteps;
  final String? llmSummary;
  final String? llmProvider;
}
