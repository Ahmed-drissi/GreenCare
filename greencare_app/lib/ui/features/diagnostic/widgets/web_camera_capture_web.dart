import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../core/icons/phosphor_icons.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';

int _viewCounter = 0;

Future<Uint8List?> platformCaptureStillPhoto(BuildContext context) async {
  return showDialog<Uint8List?>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const _WebCameraSnapshotDialog(),
  );
}

class _WebCameraSnapshotDialog extends StatefulWidget {
  const _WebCameraSnapshotDialog();

  @override
  State<_WebCameraSnapshotDialog> createState() =>
      _WebCameraSnapshotDialogState();
}

class _WebCameraSnapshotDialogState extends State<_WebCameraSnapshotDialog> {
  late final String _viewType = 'greencare-cam-snapshot-${_viewCounter++}';
  final web.HTMLVideoElement _video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..playsInline = true
    ..style.width = '100%'
    ..style.height = '100%'
    ..style.objectFit = 'cover';

  web.MediaStream? _stream;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _video,
    );
    _startCamera();
  }

  Future<void> _startCamera() async {
    try {
      final constraints = web.MediaStreamConstraints(
        video: {'facingMode': 'environment'}.jsify()!,
        audio: false.toJS,
      );
      final stream =
          await web.window.navigator.mediaDevices.getUserMedia(constraints).toDart;
      if (!mounted) {
        _stopStream(stream);
        return;
      }
      _stream = stream;
      _video.srcObject = stream;
      await _video.play().toDart;
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  void _stopStream([web.MediaStream? target]) {
    final s = target ?? _stream;
    if (s == null) return;
    final tracks = s.getTracks().toDart;
    for (final track in tracks) {
      track.stop();
    }
    if (target == null) _stream = null;
  }

  void _captureAndClose() {
    final w = _video.videoWidth > 0 ? _video.videoWidth : 640;
    final h = _video.videoHeight > 0 ? _video.videoHeight : 480;
    final canvas = web.HTMLCanvasElement()
      ..width = w
      ..height = h;
    final ctx = canvas.context2D;
    ctx.drawImage(_video, 0, 0, w, h);
    final dataUrl = canvas.toDataURL('image/jpeg', 0.92.toJS);
    final comma = dataUrl.indexOf(',');
    final bytes = comma >= 0 ? base64Decode(dataUrl.substring(comma + 1)) : null;
    _stopStream();
    Navigator.of(context).pop(bytes);
  }

  @override
  void dispose() {
    _stopStream();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    return Dialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.xl),
        side: BorderSide(color: c.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(PhosphorIconsRegular.camera, size: 18, color: c.accent),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      isEn ? 'Take a leaf photo' : 'Prendre une photo de feuille',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _stopStream();
                      Navigator.of(context).pop(null);
                    },
                  ),
                ],
              ),
              const SizedBox(height: Gap.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.lg),
                child: Container(
                  height: 280,
                  width: double.infinity,
                  color: c.canvas,
                  child: _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(Gap.lg),
                            child: Text(
                              isEn
                                  ? 'Camera unavailable. Use "From gallery" to upload a photo.'
                                  : 'Caméra indisponible. Utilisez « Depuis la galerie » pour importer une photo.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        )
                      : Stack(
                          children: [
                            Positioned.fill(
                              child: HtmlElementView(viewType: _viewType),
                            ),
                            if (!_ready)
                              Center(
                                child: CircularProgressIndicator(
                                  color: c.accent,
                                ),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: Gap.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GhostButton(
                    label: isEn ? 'Cancel' : 'Annuler',
                    onPressed: () {
                      _stopStream();
                      Navigator.of(context).pop(null);
                    },
                  ),
                  const SizedBox(width: Gap.sm),
                  PrimaryButton(
                    label: isEn ? 'Capture photo' : 'Capturer',
                    icon: PhosphorIconsRegular.camera,
                    expand: false,
                    onPressed: _ready && _error == null ? _captureAndClose : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
