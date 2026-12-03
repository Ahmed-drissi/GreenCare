import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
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

/// On-device voice service backed by `speech_to_text` and `flutter_tts`.
class DeviceVoiceService implements VoiceService {
  SpeechToText? _stt;
  FlutterTts? _tts;

  bool _sttInitialized = false;
  bool _ttsInitialized = false;

  void Function()? _activeSttDone;
  void Function(String message)? _activeSttError;
  void Function()? _activeTtsComplete;

  String _sttLocale(String lang) => lang == 'fr' ? 'fr_FR' : 'en_US';
  String _ttsLocale(String lang) => lang == 'fr' ? 'fr-FR' : 'en-US';

  SpeechToText _ensureStt() => _stt ??= SpeechToText();
  FlutterTts _ensureTts() => _tts ??= FlutterTts();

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
      final tts = _ensureTts();
      if (!_ttsInitialized) {
        tts.setCompletionHandler(_completeActiveTts);
        tts.setCancelHandler(_completeActiveTts);
        tts.setErrorHandler((_) => _completeActiveTts());
        _ttsInitialized = true;
      }

      await tts.stop();
      _activeTtsComplete = onComplete;

      await tts.setLanguage(_ttsLocale(lang));
      await tts.setSpeechRate(0.5);
      await tts.setPitch(1.0);
      await tts.speak(clean);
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
      final tts = _tts;
      if (tts != null) {
        await tts.stop();
      }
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
