import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// How writing into the export folder went.
enum FolderWriteResult {
  written,

  /// No folder chosen yet (or it was forgotten).
  noFolder,

  /// The folder is gone or no longer grants access (moved, deleted, the
  /// permission was revoked): choose it again.
  lost,

  /// Writing failed for another reason (disk full…).
  failed,

  /// This platform has no folder support: share the file instead.
  unsupported,
}

/// The folder the user picked once for Obsidian exports (their vault, or a
/// folder inside it), remembered across launches:
///
/// - iOS: a document-picker folder kept as a security-scoped bookmark
///   (ios/Runner/ExportFolderPlugin.swift).
/// - Android: a Storage Access Framework tree with a persisted permission
///   (android/…/ExportFolderPlugin.kt).
///
/// Elsewhere [supported] is false and callers fall back to the share sheet.
class ExportFolder {
  ExportFolder({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('kachaow/export_folder');

  final MethodChannel _channel;

  /// Only the phone builds carry the native side.
  static bool get supported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  /// The chosen folder's display name, or null when none is set.
  Future<String?> name() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('folderName');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Opens the system folder picker; the new folder's name, or null when
  /// the user cancelled (the old choice, if any, stays).
  Future<String?> pick() async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<String>('pickFolder');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Forgets the folder (and releases its permission on Android).
  Future<void> clear() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Writes [content] (UTF-8) as [fileName] in the folder, replacing a
  /// file of that name — re-exporting a book updates its note.
  Future<FolderWriteResult> write(String fileName, String content) async {
    if (!supported) return FolderWriteResult.unsupported;
    try {
      final r = await _channel.invokeMethod<String>('writeFile', {
        'name': fileName,
        'content': content,
      });
      return switch (r) {
        'ok' => FolderWriteResult.written,
        'noFolder' => FolderWriteResult.noFolder,
        'lost' => FolderWriteResult.lost,
        _ => FolderWriteResult.failed,
      };
    } on MissingPluginException {
      return FolderWriteResult.unsupported;
    } on PlatformException {
      return FolderWriteResult.failed;
    }
  }
}
