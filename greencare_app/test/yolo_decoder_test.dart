import 'package:flutter_test/flutter_test.dart';
import 'package:greencare/data/services/yolo_decoder.dart';
import 'package:greencare/domain/models/diagnostic.dart';

void main() {
  test('YoloDecoder decodes 29-class [1, 33, 2100] tensor, applies NMS & letterbox unpadding', () {
    const channels = 4 + 29;
    final output = List<double>.filled(channels * YoloDecoder.numAnchors, 0.0);

    // Anchor 0: Tomato Early blight leaf (class 18) with score 0.91 at center
    output[0 * YoloDecoder.numAnchors + 0] = 0.5;
    output[1 * YoloDecoder.numAnchors + 0] = 0.5;
    output[2 * YoloDecoder.numAnchors + 0] = 0.4;
    output[3 * YoloDecoder.numAnchors + 0] = 0.4;
    output[(4 + 18) * YoloDecoder.numAnchors + 0] = 0.91;

    // Anchor 1: Overlapping duplicate box with lower score 0.72 -> should be suppressed by NMS
    output[0 * YoloDecoder.numAnchors + 1] = 0.51;
    output[1 * YoloDecoder.numAnchors + 1] = 0.51;
    output[2 * YoloDecoder.numAnchors + 1] = 0.4;
    output[3 * YoloDecoder.numAnchors + 1] = 0.4;
    output[(4 + 18) * YoloDecoder.numAnchors + 1] = 0.72;

    final boxes = YoloDecoder.decode(output, origWidth: 640, origHeight: 320);

    expect(boxes.length, 1);
    expect(boxes.first.label, 'Tomato Early blight leaf');
    expect(boxes.first.confidence, closeTo(0.91, 0.001));
    expect(boxes.first.isHealthy, isFalse);
    expect(YoloDecoder.toLeafDisease(boxes.first.label), LeafDisease.earlyBlight);
    expect(boxes.first.x1, closeTo(0.3, 0.01));
    expect(boxes.first.x2, closeTo(0.7, 0.01));
  });
}
