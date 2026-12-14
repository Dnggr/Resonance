import 'dart:convert';
import 'package:hive/hive.dart';

/// Hive keys are limited to 255 bytes, which long non-ASCII file paths
/// exceed (and corrupt the box). Key path-based records by a 64-bit FNV-1a
/// hash instead and keep the path in the value.
String safeKey(String text) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(text)) {
    h ^= b;
    h *= 0x100000001b3;
  }
  return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

/// Keys written before [safeKey] existed were raw absolute paths.
bool isLegacyPathKey(Object? key) => key is String && key.startsWith('/');

/// Deletes records under raw-path keys (for caches that can be rebuilt).
Future<void> dropLegacyPathKeys(Box<dynamic> box) =>
    box.deleteAll(box.keys.where(isLegacyPathKey).toList());
