import 'dart:typed_data';

/// The web's file picker; elsewhere the platform dialogs are used instead.
Future<({String name, Uint8List bytes, String? mime})?> pickFileWeb({
  String? accept,
}) => throw UnsupportedError('web only');
