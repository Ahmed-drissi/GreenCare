import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Abstraction over on-device Speech-to-Text (STT) and Text-to-Speech (TTS).
abstract class VoiceService {
  Future<bool> startListening({
    required String lang,
    required void Function(String text, bool isFinal) onResult,
    required void Function() onDone,
    void Function(String message)? onError,
  });

  Future<void> stopListening();

  Future<void> speak(
    String text, {
    required String lang,
    required void Function() onComplete,
  });

  Future<void> stopSpeaking();

  Future<void> dispose();
}

/// On-device voice service backed by `speech_to_text` and native platform TTS.
class DeviceVoiceService implements VoiceService {
  static const MethodChannel _ttsChannel = MethodChannel('com.greencare/tts');

  SpeechToText? _stt;

  bool _sttInitialized = false;
  bool _ttsHandlerRegistered = false;

  void Function()? _activeSttDone;
  void Function(String message)? _activeSttError;
  void Function()? _activeTtsComplete;

  String _sttLocale(String lang) => lang == 'fr' ? 'fr_FR' : 'en_US';
  String _ttsLocale(String lang) => lang == 'fr' ? 'fr-FR' : 'en-US';

  SpeechToText _ensureStt() => _stt ??= SpeechToText();

  @override
  Future<bool> startListening({
    required String lang,
    required void Function(String text, bool isFinal) onResult,
    required void Function() onDone,
    void Function(String message)? onError,
  }) async {
    _activeSttDone = onDone;
    _activeSttError = onError;

    try {
      final stt = _ensureStt();
      if (!_sttInitialized) {
        final available = await stt.initialize(
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              _activeSttDone?.call();
            }
          },
          onError: (err) {
            _activeSttError?.call(err.errorMsg);
          },
        );
        if (!available) {
          onError?.call(
            lang == 'fr'
                ? 'Reconnaissance vocale indisponible ou permission microphone refusée.'
                : 'Speech recognition unavailable or microphone permission denied.',
          );
          return false;
        }
        _sttInitialized = true;
      }

      if (stt.isListening) {
        await stt.stop();
      }

      await stt.listen(
        onResult: (result) => onResult(result.recognizedWords, result.finalResult),
        listenOptions: SpeechListenOptions(
          localeId: _sttLocale(lang),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
      return true;
    } on MissingPluginException {
      onError?.call(
        lang == 'fr'
            ? 'Reconnaissance vocale non prise en charge sur cette plateforme.'
            : 'Speech recognition is not supported on this platform.',
      );
      return false;
    } on PlatformException catch (e) {
      onError?.call(
        e.message ??
            (lang == 'fr'
                ? 'Erreur lors du démarrage du microphone.'
                : 'Failed to start microphone.'),
      );
      return false;
    }
  }

  @override
  Future<void> stopListening() async {
    try {
      final stt = _stt;
      if (stt != null && stt.isListening) {
        await stt.stop();
      }
    } on MissingPluginException {
      // Ignore in tests or unsupported environments.
    } on PlatformException {
      // Ignore stop failures.
    }
  }

  String _sanitizeForSpeech(String raw) {
    return raw
        .replaceAll(RegExp(r'[*#`_~]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _ensureTtsHandler() {
    if (_ttsHandlerRegistered) return;
    _ttsChannel.setMethodCallHandler((call) async {
      if (call.method == 'onComplete') {
        _completeActiveTts();
      }
    });
    _ttsHandlerRegistered = true;
  }

  void _completeActiveTts() {
    final cb = _activeTtsComplete;
    _activeTtsComplete = null;
    cb?.call();
  }

  @override
  Future<void> speak(
    String text, {
    required String lang,
    required void Function() onComplete,
  }) async {
    final clean = _sanitizeForSpeech(text);
    if (clean.isEmpty) {
      onComplete();
      return;
    }

    try {
      _ensureTtsHandler();
      _activeTtsComplete = onComplete;
      await _ttsChannel.invokeMethod<void>('speak', {
        'text': clean,
        'locale': _ttsLocale(lang),
        'rate': 1.0,
        'pitch': 1.0,
      });
    } on MissingPluginException {
      _completeActiveTts();
    } on PlatformException {
      _completeActiveTts();
    }
  }

  @override
  Future<void> stopSpeaking() async {
    _activeTtsComplete = null;
    try {
      await _ttsChannel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Ignore in tests or unsupported environments.
    } on PlatformException {
      // Ignore stop failures.
    }
  }

  @override
  Future<void> dispose() async {
    _activeSttDone = null;
    _activeSttError = null;
    await stopListening();
    await stopSpeaking();
  }
}
