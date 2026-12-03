import 'package:web/web.dart' as web;

import 'chat_storage.dart';

class _WebChatStorage implements ChatStorage {
  static const String _key = 'greencare_chat_history';

  @override
  Future<String?> readRaw() async {
    try {
      return web.window.localStorage.getItem(_key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeRaw(String data) async {
    try {
      web.window.localStorage.setItem(_key, data);
    } catch (_) {
      // Ignore storage quota or private browsing errors.
    }
  }
}

ChatStorage createPlatformChatStorage() => _WebChatStorage();
