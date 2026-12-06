import 'dart:typed_data';

import 'plant_detector.dart';

Future<void> platformWarmup() async {}

Future<PlantDetectionOutcome> platformDetect(Uint8List imageBytes) async {
  return const PlantDetectionOutcome(
    detections: [],
    modelName: 'plant_detector_int8.tflite (stub)',
  );
}
