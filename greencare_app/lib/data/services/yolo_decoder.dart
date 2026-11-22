import 'dart:math' as math;

import '../../domain/models/diagnostic.dart';

/// Pure-Dart YOLO post-processor for `plant_detector_int8.tflite`
/// (`[1, 3, 320, 320]` NCHW float32 input -> `[1, 33, 2100]` output).
class YoloDecoder {
  YoloDecoder._();

  static const int inputSize = 320;
  static const int numAnchors = 2100;
  static const double defaultConfThreshold = 0.25;
  static const double defaultIouThreshold = 0.45;

  /// Exact 29 class labels embedded in `plant_detector_int8.tflite` (`metadata.json`).
  static const List<String> plantDocClasses = [
    'Apple Scab Leaf',
    'Apple leaf',
    'Apple rust leaf',
    'Bell_pepper leaf',
    'Bell_pepper leaf spot',
    'Blueberry leaf',
    'Cherry leaf',
    'Corn Gray leaf spot',
    'Corn leaf blight',
    'Corn rust leaf',
    'Peach leaf',
    'Potato leaf',
    'Potato leaf early blight',
    'Potato leaf late blight',
    'Raspberry leaf',
    'Soyabean leaf',
    'Squash Powdery mildew leaf',
    'Strawberry leaf',
    'Tomato Early blight leaf',
    'Tomato Septoria leaf spot',
    'Tomato leaf',
    'Tomato leaf bacterial spot',
    'Tomato leaf late blight',
    'Tomato leaf mosaic virus',
    'Tomato leaf yellow virus',
    'Tomato mold leaf',
    'Tomato two spotted spider mites leaf',
    'grape leaf',
    'grape leaf black rot',
  ];

  static const Set<String> _healthyClasses = {
    'Apple leaf',
    'Bell_pepper leaf',
    'Blueberry leaf',
    'Cherry leaf',
    'Peach leaf',
    'Potato leaf',
    'Raspberry leaf',
    'Soyabean leaf',
    'Strawberry leaf',
    'Tomato leaf',
    'grape leaf',
  };

  static bool isHealthyClass(String label) => _healthyClasses.contains(label);

  static LeafDisease toLeafDisease(String label) {
    if (isHealthyClass(label)) return LeafDisease.healthy;
    final lower = label.toLowerCase();
    if (lower.contains('mildew') ||
        lower.contains('mold') ||
        lower.contains('rust') ||
        lower.contains('scab')) {
      return LeafDisease.mildew;
    }
    return LeafDisease.earlyBlight;
  }

  static List<TreatmentStep> treatmentFor(String label) {
    if (isHealthyClass(label)) {
      return const [TreatmentStep.keep, TreatmentStep.monitor];
    }
    final lower = label.toLowerCase();
    if (lower.contains('mildew') || lower.contains('mold')) {
      return const [
        TreatmentStep.isolate,
        TreatmentStep.humidity,
        TreatmentStep.foliar,
        TreatmentStep.copper,
        TreatmentStep.monitor,
      ];
    }
    if (lower.contains('virus') || lower.contains('mites')) {
      return const [
        TreatmentStep.isolate,
        TreatmentStep.remove,
        TreatmentStep.monitor,
      ];
    }
    return const [
      TreatmentStep.remove,
      TreatmentStep.foliar,
      TreatmentStep.humidity,
      TreatmentStep.copper,
      TreatmentStep.monitor,
    ];
  }

  /// Decodes raw `[1, 4 + numClasses, 2100]` float output into NMS-filtered boxes
  /// mapped back to normalized `[0..1]` coordinates of the original image.
  static List<DetectionBox> decode(
    List<double> output, {
    required int origWidth,
    required int origHeight,
    double confThreshold = defaultConfThreshold,
    double iouThreshold = defaultIouThreshold,
    int maxDetections = 10,
  }) {
    final numClasses = plantDocClasses.length;
    final expectedLen = (4 + numClasses) * numAnchors;
    if (output.length < expectedLen || origWidth <= 0 || origHeight <= 0) {
      return const [];
    }

    final scale = math.min(inputSize / origWidth, inputSize / origHeight);
    final newW = origWidth * scale;
    final newH = origHeight * scale;
    final padX = (inputSize - newW) / 2.0;
    final padY = (inputSize - newH) / 2.0;

    final candidates = <DetectionBox>[];

    for (var i = 0; i < numAnchors; i++) {
      var bestScore = -1.0;
      var bestClass = -1;
      for (var c = 0; c < numClasses; c++) {
        final score = output[(4 + c) * numAnchors + i];
        if (score > bestScore) {
          bestScore = score;
          bestClass = c;
        }
      }
      if (bestScore < confThreshold || bestClass < 0) continue;

      var cx = output[0 * numAnchors + i];
      var cy = output[1 * numAnchors + i];
      var w = output[2 * numAnchors + i];
      var h = output[3 * numAnchors + i];

      // Convert normalized [0..1] coords from `_NormalizeCoords` to 320px space.
      if (cx <= 2.0 && cy <= 2.0 && w <= 2.0 && h <= 2.0) {
        cx *= inputSize;
        cy *= inputSize;
        w *= inputSize;
        h *= inputSize;
      }

      final px1 = cx - w / 2.0;
      final py1 = cy - h / 2.0;
      final px2 = cx + w / 2.0;
      final py2 = cy + h / 2.0;

      final x1 = ((px1 - padX) / newW).clamp(0.0, 1.0);
      final y1 = ((py1 - padY) / newH).clamp(0.0, 1.0);
      final x2 = ((px2 - padX) / newW).clamp(0.0, 1.0);
      final y2 = ((py2 - padY) / newH).clamp(0.0, 1.0);

      if (x2 <= x1 || y2 <= y1) continue;

      final label = plantDocClasses[bestClass];
      candidates.add(
        DetectionBox(
          label: label,
          confidence: bestScore.clamp(0.0, 1.0),
          x1: x1,
          y1: y1,
          x2: x2,
          y2: y2,
          isHealthy: isHealthyClass(label),
        ),
      );
    }

    candidates.sort((a, b) => b.confidence.compareTo(a.confidence));
    final kept = <DetectionBox>[];

    for (final box in candidates) {
      var suppressed = false;
      for (final prev in kept) {
        if (_iou(box, prev) > iouThreshold) {
          suppressed = true;
          break;
        }
      }
      if (!suppressed) {
        kept.add(box);
        if (kept.length >= maxDetections) break;
      }
    }

    return kept;
  }

  static double _iou(DetectionBox a, DetectionBox b) {
    final ix1 = math.max(a.x1, b.x1);
    final iy1 = math.max(a.y1, b.y1);
    final ix2 = math.min(a.x2, b.x2);
    final iy2 = math.min(a.y2, b.y2);
    final iw = math.max(0.0, ix2 - ix1);
    final ih = math.max(0.0, iy2 - iy1);
    final inter = iw * ih;
    if (inter <= 0) return 0.0;
    final areaA = (a.x2 - a.x1) * (a.y2 - a.y1);
    final areaB = (b.x2 - b.x1) * (b.y2 - b.y1);
    final union = areaA + areaB - inter;
    return union <= 0 ? 0.0 : inter / union;
  }
}
