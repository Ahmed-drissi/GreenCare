import 'dart:typed_data';

import '../../domain/models/diagnostic.dart';
import 'plant_detector_stub.dart'
    if (dart.library.js_interop) 'plant_detector_web.dart'
    if (dart.library.io) 'plant_detector_io.dart';

class PlantDetectionOutcome {
  const PlantDetectionOutcome({
    required this.detections,
    required this.modelName,
    this.imageWidth = 320,
    this.imageHeight = 320,
  });

  final List<DetectionBox> detections;
  final String modelName;
  final int imageWidth;
  final int imageHeight;
}

/// On-device TFLite inference runner for `plant_detector_int8.tflite`.
abstract class PlantDetector {
  static Future<void> warmup() => platformWarmup();

  static Future<PlantDetectionOutcome> detect(Uint8List imageBytes) =>
      platformDetect(imageBytes);
}
