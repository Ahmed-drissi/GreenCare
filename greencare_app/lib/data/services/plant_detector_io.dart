import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'plant_detector.dart';
import 'yolo_decoder.dart';

const String _modelAssetPath = 'assets/models/plant_detector_int8.tflite';
Interpreter? _cachedInterpreter;

Future<File> _materializeModelFile() async {
  final byteData = await rootBundle.load(_modelAssetPath);
  final bytes = byteData.buffer.asUint8List(
    byteData.offsetInBytes,
    byteData.lengthInBytes,
  );
  final file = File('${Directory.systemTemp.path}/plant_detector_int8.tflite');
  if (!await file.exists() || await file.length() != bytes.length) {
    await file.writeAsBytes(bytes, flush: true);
  }
  return file;
}

Future<Interpreter> _getInterpreter() async {
  if (_cachedInterpreter != null) return _cachedInterpreter!;
  // Use Interpreter.fromFile (TfLiteModelCreateFromFile) rather than
  // Interpreter.fromAsset/fromBuffer because plant_detector_int8.tflite stores
  // some weights using FlatBuffer offset+size references past the main table.
  final modelFile = await _materializeModelFile();
  final options = InterpreterOptions()..threads = 2;
  try {
    _cachedInterpreter = Interpreter.fromFile(modelFile, options: options);
  } catch (_) {
    options.delete();
    _cachedInterpreter = Interpreter.fromFile(modelFile);
  }
  return _cachedInterpreter!;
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

  final scale = math.min(size / origWidth, size / origHeight);
  final newW = math.max(1, (origWidth * scale).round());
  final newH = math.max(1, (origHeight * scale).round());
  final padX = ((size - newW) / 2).floor();
  final padY = ((size - newH) / 2).floor();

  final resized = img.copyResize(decoded, width: newW, height: newH);
  final canvas = img.Image(width: size, height: size);
  img.fill(canvas, color: img.ColorRgb8(114, 114, 114));
  img.compositeImage(canvas, resized, dstX: padX, dstY: padY);

  // Build NCHW [1, 3, 320, 320] Float32 normalized [0..1] in a flat ByteBuffer
  // to avoid tflite_flutter's slow recursive nested-List conversion on Android.
  const planeSize = size * size;
  final inputBuffer = Float32List(3 * planeSize);
  for (var y = 0; y < size; y++) {
    final rowOffset = y * size;
    for (var x = 0; x < size; x++) {
      final pixel = canvas.getPixel(x, y);
      final idx = rowOffset + x;
      inputBuffer[idx] = pixel.r / 255.0;
      inputBuffer[planeSize + idx] = pixel.g / 255.0;
      inputBuffer[planeSize * 2 + idx] = pixel.b / 255.0;
    }
  }

  final channels = 4 + YoloDecoder.plantDocClasses.length;
  final outputBuffer = Float32List(channels * YoloDecoder.numAnchors);

  final interpreter = await _getInterpreter();
  interpreter.run(inputBuffer.buffer, outputBuffer.buffer);

  final boxes = YoloDecoder.decode(
    outputBuffer,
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
