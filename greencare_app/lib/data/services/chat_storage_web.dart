import 'package:web/web.dart' as web;

import 'chat_storage.dart';

class _WebChatStorage implements ChatStorage {
  String _keyFor(String namespace) {
    final cleaned = namespace.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safe = cleaned.isEmpty ? 'default' : cleaned;
    return 'greencare_chat_history_$safe';
  }

  @override
  Future<String?> readRaw({String namespace = 'default'}) async {
    try {
      return web.window.localStorage.getItem(_keyFor(namespace));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeRaw(String data, {String namespace = 'default'}) async {
    try {
      web.window.localStorage.setItem(_keyFor(namespace), data);
    } catch (_) {
      // Ignore storage quota or private browsing errors.
    }
  }
}

ChatStorage createPlatformChatStorage() => _WebChatStorage();
