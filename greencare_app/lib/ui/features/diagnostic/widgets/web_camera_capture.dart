import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'web_camera_capture_stub.dart'
    if (dart.library.js_interop) 'web_camera_capture_web.dart';

/// Captures a single still photograph on Web using the device camera
/// (stops the stream immediately on capture/cancel; no continuous inference).
/// Returns null if the user cancels or if no camera is available.
Future<Uint8List?> captureStillPhotoFromWebCamera(BuildContext context) =>
    platformCaptureStillPhoto(context);
