import 'package:flutter/services.dart';

abstract final class ResourceCache {
  static const channel = MethodChannel('com.sphereticx.miusicx/cache');

  static Future<Uint8List?> read(String category, String key) async {
    try {
      return await channel.invokeMethod<Uint8List>('read', {
        'category': category,
        'key': key,
      });
    } on Exception {
      return null;
    }
  }

  static Future<void> remove(String category, String key) async {
    try {
      await channel.invokeMethod<void>('remove', {
        'category': category,
        'key': key,
      });
    } on Exception {
      /* An unavailable cache never blocks a fresh request. */
    }
  }

  static Future<void> write(
    String category,
    String key,
    Uint8List bytes, {
    int expires = 0,
  }) async {
    try {
      await channel.invokeMethod<void>('write', {
        'category': category,
        'key': key,
        'bytes': bytes,
        'expires': expires,
      });
    } on Exception {
      /* A missing platform cache or full disk is nonfatal. */
    }
  }
}
