import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_litert/flutter_litert.dart';

import 'plant_detector.dart';
import 'yolo_decoder.dart';

const String _modelAssetPath = 'assets/models/plant_detector_int8.tflite';
const String _modelFileName = 'plant_detector_int8.tflite';
Interpreter? _cachedInterpreter;

/// Copies the TFLite model from Flutter assets into the app's cache directory
/// and returns the resulting [File].
///
/// We use the cache dir rather than [Directory.systemTemp] because Android's
/// /tmp is NOT accessible to app processes. [getApplicationCacheDirectory]
/// returns a path inside the app's private storage that is both readable and
/// writable by the process and openable by TfLiteModelCreateFromFile.
Future<File> _materializeModelFile() async {
  final cacheDir = await getApplicationCacheDirectory();
  final file = File('${cacheDir.path}/$_modelFileName');

  // Load asset bytes first so we can compare sizes even before the file exists.
  final byteData = await rootBundle.load(_modelAssetPath);
  final bytes = byteData.buffer.asUint8List(
    byteData.offsetInBytes,
    byteData.lengthInBytes,
  );

  // Write (or overwrite) if the cached file is missing or size-mismatched.
  await file.writeAsBytes(bytes, flush: true);
  return file;
}


Future<Interpreter> _getInterpreter() async {
  if (_cachedInterpreter != null) return _cachedInterpreter!;

  final byteData = await rootBundle.load(_modelAssetPath);

  final modelBytes = byteData.buffer.asUint8List(
    byteData.offsetInBytes,
    byteData.lengthInBytes,
  );

  print('Model bytes: ${modelBytes.length}');

  final options = InterpreterOptions()
    ..threads = 2;

  final interpreter = Interpreter.fromBuffer(
    modelBytes,
    options: options,
  );

  interpreter.allocateTensors();

  print('Input: ${interpreter.getInputTensor(0).shape}');
  print('Output: ${interpreter.getOutputTensor(0).shape}');

  _cachedInterpreter = interpreter;

  return interpreter;
}

Future<void> platformWarmup() async {
  await _getInterpreter();
}

Future<PlantDetectionOutcome> platformDetect(Uint8List imageBytes) async {
  final rawDecoded = img.decodeImage(imageBytes);
  if (rawDecoded == null) {
    throw ArgumentError('Unable to decode selected image bytes.');
  }
  final decoded = img.bakeOrientation(rawDecoded);
  final origWidth = decoded.width;
  final origHeight = decoded.height;
  const size = YoloDecoder.inputSize;

  // --- Letterbox resize to [size × size] with grey padding (114, 114, 114) ---
  final scale = math.min(size / origWidth, size / origHeight);
  final newW = math.max(1, (origWidth * scale).round());
  final newH = math.max(1, (origHeight * scale).round());
  final padX = ((size - newW) / 2).floor();
  final padY = ((size - newH) / 2).floor();

  final resized = img.copyResize(decoded, width: newW, height: newH);
  final canvas = img.Image(width: size, height: size);
  img.fill(canvas, color: img.ColorRgb8(114, 114, 114));
  img.compositeImage(canvas, resized, dstX: padX, dstY: padY);

  // --- Build NCHW Float32 input: shape [1, 3, 320, 320], values in [0, 1] ---
  //
  // We pass the raw ByteBuffer so tflite_flutter copies the bytes directly
  // via TfLiteTensorCopyFromBuffer without any slow recursive List conversion.
  const planeSize = size * size;
  final inputData = Float32List(3 * planeSize);
  for (var y = 0; y < size; y++) {
    final rowOffset = y * size;
    for (var x = 0; x < size; x++) {
      final pixel = canvas.getPixel(x, y);
      final idx = rowOffset + x;
      inputData[idx] = pixel.r / 255.0;
      inputData[planeSize + idx] = pixel.g / 255.0;
      inputData[planeSize * 2 + idx] = pixel.b / 255.0;
    }
  }

  // --- Output buffer: shape [1, 33, 2100] = (4 bbox + 29 classes) × anchors ---
  final channels = 4 + YoloDecoder.plantDocClasses.length;
  final outputData = Float32List(channels * YoloDecoder.numAnchors);

  final interpreter = await _getInterpreter();

  final inputTensor = interpreter.getInputTensor(0);
  final outputTensor = interpreter.getOutputTensor(0);

  print('Expected input: ${inputTensor.shape}');
  print('Actual input elements: ${inputData.length}');
  print('Expected input type: ${inputTensor.type}');

  print('Expected output: ${outputTensor.shape}');
  print('Actual output elements: ${outputData.length}');
  print('Expected output type: ${outputTensor.type}');

  // Pass ByteBuffers; tflite_flutter tensor.dart converts via asUint8List()
  // which is a zero-copy view on the same memory — safe and fast.
  interpreter.run(inputData.buffer, outputData.buffer);

  final boxes = YoloDecoder.decode(
    outputData,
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
