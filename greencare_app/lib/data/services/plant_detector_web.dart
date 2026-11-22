import 'dart:js_interop';
import 'dart:typed_data';

import 'plant_detector.dart';
import 'yolo_decoder.dart';

@JS('greenCareTflite')
external _GreenCareTflite? get _jsTflite;

extension type _GreenCareTflite._(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> warmup();
  external JSPromise<_JsDetectResult> detect(JSUint8Array imageBytes);
}

extension type _JsDetectResult._(JSObject _) implements JSObject {
  external int get origWidth;
  external int get origHeight;
  external JSFloat32Array get output;
}

Future<void> platformWarmup() async {
  final bridge = _jsTflite;
  if (bridge == null) return;
  await bridge.warmup().toDart;
}

Future<PlantDetectionOutcome> platformDetect(Uint8List imageBytes) async {
  final bridge = _jsTflite;
  if (bridge == null) {
    throw StateError(
      'LiteRT.js runtime is not loaded in this browser session.',
    );
  }
  final res = await bridge.detect(imageBytes.toJS).toDart;
  final output = res.output.toDart;
  final boxes = YoloDecoder.decode(
    output,
    origWidth: res.origWidth,
    origHeight: res.origHeight,
  );
  return PlantDetectionOutcome(
    detections: boxes,
    modelName: 'plant_detector_int8.tflite (LiteRT WASM)',
    imageWidth: res.origWidth,
    imageHeight: res.origHeight,
  );
}
