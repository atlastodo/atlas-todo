// Saving and opening a text file (DT-1, DT-3) through the platform's file dialogs: on the desktop
// its save dialog, on Android its "save to…" picker (the `atlas/files` channel), on the web a
// download. Tests replace [fileIo].

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;

import 'package:file_selector/file_selector.dart';

import 'file_pick.dart';

class FileIo {
  const FileIo();

  static const _files = MethodChannel('atlas/files');

  /// DT-1: asks where to save (the web downloads it), then writes. False when cancelled; throws
  /// when it could not be written.
  Future<bool> saveText(String name, String text) async {
    final bytes = utf8.encode(text);
    if (kIsWeb) {
      downloadWeb(name, bytes, 'application/json');
      return true;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _files.invokeMethod<bool>('saveText', {
            'name': name,
            'text': text,
            'mime': 'application/json',
          }) ??
          false;
    }
    final loc = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [_json],
    );
    if (loc == null) return false;
    await XFile.fromData(
      bytes,
      mimeType: 'application/json',
      name: name,
    ).saveTo(loc.path);
    return true;
  }

  /// A picked file's text; null when cancelled. Throws [UnsupportedError] where files cannot be opened.
  Future<String?> openText() async {
    if (kIsWeb) {
      final f = await pickFileWeb(accept: '.json,application/json');
      return f == null ? null : utf8.decode(f.bytes);
    }
    final XFile? f;
    try {
      f = await openFile(acceptedTypeGroups: const [_json]);
    } on Object {
      throw UnsupportedError('no file dialog here');
    }
    return f?.readAsString();
  }

  /// A picked file's name and bytes, of one of [extensions]; null when cancelled. Throws
  /// [UnsupportedError] where files cannot be opened.
  Future<({String name, List<int> bytes})?> openBytes(
    List<String> extensions,
    String label,
  ) async {
    if (kIsWeb) {
      final f = await pickFileWeb(
        accept: [for (final e in extensions) '.$e'].join(','),
      );
      return f == null ? null : (name: f.name, bytes: f.bytes);
    }
    final XFile? f;
    try {
      f = await openFile(
        acceptedTypeGroups: [XTypeGroup(label: label, extensions: extensions)],
      );
    } on Object {
      throw UnsupportedError('no file dialog here');
    }
    if (f == null) return null;
    return (name: f.name, bytes: await f.readAsBytes());
  }

  /// AT-1: any picked file's name, bytes and type; null when cancelled. Throws [UnsupportedError]
  /// where files cannot be opened.
  Future<({String name, List<int> bytes, String? mime})?> openAny() async {
    if (kIsWeb) return pickFileWeb();
    final XFile? f;
    try {
      f = await openFile();
    } on Object {
      throw UnsupportedError('no file dialog here');
    }
    if (f == null) return null;
    return (name: f.name, bytes: await f.readAsBytes(), mime: f.mimeType);
  }

  /// AT-4: saves [bytes] where the person picks (a download on the web). False when cancelled;
  /// throws when it could not be written.
  Future<bool> saveBytes(String name, List<int> bytes, String mime) async {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    if (kIsWeb) {
      downloadWeb(name, data, mime);
      return true;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _files.invokeMethod<bool>('saveBytes', {
            'name': name,
            'bytes': data,
            'mime': mime,
          }) ??
          false;
    }
    final loc = await getSaveLocation(suggestedName: name);
    if (loc == null) return false;
    await XFile.fromData(data, mimeType: mime, name: name).saveTo(loc.path);
    return true;
  }
}

const _json = XTypeGroup(
  label: 'JSON',
  extensions: ['json'],
  mimeTypes: ['application/json'],
);

FileIo fileIo = const FileIo();
