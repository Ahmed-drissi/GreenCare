import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'chat_storage.dart';

class _IoChatStorage implements ChatStorage {
  String _safeNamespace(String namespace) {
    final cleaned = namespace.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'default' : cleaned;
  }

  Future<File?> _resolveFile(String namespace) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final safe = _safeNamespace(namespace);
      return File('${dir.path}/greencare_chat_history_$safe.json');
    } on MissingPluginException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<String?> readRaw({String namespace = 'default'}) async {
    try {
      final file = await _resolveFile(namespace);
      if (file == null || !await file.exists()) return null;
      return await file.readAsString();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> writeRaw(String data, {String namespace = 'default'}) async {
    try {
      final file = await _resolveFile(namespace);
      if (file == null) return;
      await file.writeAsString(data, flush: true);
    } on FileSystemException {
      // Ignore write failures on restricted filesystems.
    }
  }
}

ChatStorage createPlatformChatStorage() => _IoChatStorage();
