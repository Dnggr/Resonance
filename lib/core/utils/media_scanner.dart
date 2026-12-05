import 'package:flutter/services.dart';

class MediaScanner {
  static const _channel = MethodChannel('com.resonance/media_scanner');

  static Future<void> scanFile(String filePath) async {
    try {
      await _channel.invokeMethod('scanFile', {'path': filePath});
    } catch (_) {}
  }
}
