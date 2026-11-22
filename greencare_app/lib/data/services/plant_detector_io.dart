import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'plant_detector.dart';
import 'yolo_decoder.dart';

Interpreter? _cachedInterpreter;

Future<Interpreter> _getInterpreter() async {
  if (_cachedInterpreter != null) return _cachedInterpreter!;
  _cachedInterpreter =
      await Interpreter.fromAsset('assets/models/plant_detector_int8.tflite');
  return _cachedInterpreter!;
}

Future<void> platformWarmup() async {
  await _getInterpreter();
}

Future<PlantDetectionOutcome> platformDetect(Uint8List imageBytes) async {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) {
    throw ArgumentError('Unable to decode selected image bytes.');
  }
  final origWidth = decoded.width;
  final origHeight = decoded.height;
  const size = YoloDecoder.inputSize;

  final scale = math.min(size / origWidth, size / origHeight);
  final newW = math.max(1, (origWidth * scale).round());
  final newH = math.max(1, (origHeight * scale).round());
  final padX = ((size - newW) / 2).floor();
  final padY = ((size - newH) / 2).floor();

  final resized = img.copyResize(decoded, width: newW, height: newH);
  final canvas = img.Image(width: size, height: size);
  img.fill(canvas, color: img.ColorRgb8(114, 114, 114));
  img.compositeImage(canvas, resized, dstX: padX, dstY: padY);

  // Build NCHW [1, 3, 320, 320] Float32 normalized [0..1]
  final rPlane = List.generate(
    size,
    (y) => List<double>.generate(size, (x) => canvas.getPixel(x, y).r / 255.0),
  );
  final gPlane = List.generate(
    size,
    (y) => List<double>.generate(size, (x) => canvas.getPixel(x, y).g / 255.0),
  );
  final bPlane = List.generate(
    size,
    (y) => List<double>.generate(size, (x) => canvas.getPixel(x, y).b / 255.0),
  );
  final input = [
    [rPlane, gPlane, bPlane],
  ];

  final channels = 4 + YoloDecoder.plantDocClasses.length;
  final output = List.generate(
    1,
    (_) => List.generate(
      channels,
      (_) => List<double>.filled(YoloDecoder.numAnchors, 0.0),
    ),
  );

  final interpreter = await _getInterpreter();
  interpreter.run(input, output);

  final flat = <double>[];
  for (var c = 0; c < channels; c++) {
    flat.addAll(output[0][c]);
  }

  final boxes = YoloDecoder.decode(
    flat,
    origWidth: origWidth,
    origHeight: origHeight,
  );
  return PlantDetectionOutcome(
    detections: boxes,
    modelName: 'plant_detector_int8.tflite (TFLite)',
    imageWidth: origWidth,
    imageHeight: origHeight,
  );
}
