/// The library folder: the header every card is compiled with, and the fonts
/// cards may use.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../domain/preamble.dart';
import 'files.dart';

const fontsDirectoryName = 'fonts';
const settingsFilename = 'settings.toml';
const fontSuffixes = {'.ttf', '.otf', '.ttc', '.otc'};

class HeaderMissingError implements Exception {
  const HeaderMissingError(this.message);

  final String message;

  @override
  String toString() => message;
}

class Library {
  Library(this.root);

  final Directory root;

  /// The fonts as last fingerprinted (path, size and modification time of
  /// each), so the fonts are hashed again only when one changes.
  String? _fontSignature;
  String _cachedFontFingerprint = '';

  Directory get fontsDirectory => Directory('${root.path}/$fontsDirectoryName');
  File get headerFile => File('${root.path}/$headerFilename');
  File get settingsFile => File('${root.path}/$settingsFilename');

  /// Makes the folders, and the default header if there is none. An existing
  /// header is never touched.
  void ensureLayout() {
    fontsDirectory.createSync(recursive: true);
    if (!headerFile.existsSync()) writeTextAtomically(headerFile, defaultHeader);
  }

  /// The header's text, or empty when there is no header file.
  String readHeader() {
    try {
      return headerFile.readAsStringSync();
    } on PathNotFoundException {
      return '';
    }
  }

  void writeHeader(String text) => writeTextAtomically(headerFile, text);

  Preamble preamble() {
    if (!headerFile.existsSync()) {
      // Rendering without the header would quietly restyle every card it touches.
      throw HeaderMissingError('${headerFile.path} is missing, so cards cannot be rendered');
    }
    return buildPreamble(readHeader(), fontFingerprint());
  }

  /// The font files under fonts/, in the order the Python app hashed them:
  /// sorted by path segment, so `a/c.otf` comes before `a-d.ttf`.
  List<File> fontFiles() {
    if (!fontsDirectory.existsSync()) return [];
    final files = [
      for (final entity in fontsDirectory.listSync(recursive: true))
        if (entity is File && fontSuffixes.contains(_suffix(entity.path).toLowerCase())) entity,
    ];
    files.sort((a, b) => _compareSegments(_relativePath(a), _relativePath(b)));
    return files;
  }

  /// A short hash of every font's path and contents. It is part of the
  /// preamble hash, so adding or changing a font re-renders the cards.
  String fontFingerprint() {
    if (!fontsDirectory.existsSync()) return '';
    final files = fontFiles();
    final signature = [
      for (final file in files)
        '${_relativePath(file)}\u0000${file.lengthSync()}\u0000${file.lastModifiedSync().microsecondsSinceEpoch}',
    ].join('\n');
    if (signature != _fontSignature) {
      _fontSignature = signature;
      _cachedFontFingerprint = _hashFonts(files);
    }
    return _cachedFontFingerprint;
  }

  String _hashFonts(List<File> files) {
    final bytes = <int>[];
    for (final file in files) {
      bytes
        ..addAll(utf8.encode(_relativePath(file)))
        ..addAll(sha256.convert(file.readAsBytesSync()).bytes);
    }
    return sha256.convert(bytes).toString().substring(0, 16);
  }

  /// What a file watcher should watch to notice the header, settings or the
  /// library itself changing.
  List<FileSystemEntity> watchedPaths() => [
    for (final entity in <FileSystemEntity>[root, headerFile, settingsFile])
      if (entity.existsSync()) entity,
  ];

  String _relativePath(File file) => file.path.substring(fontsDirectory.path.length + 1);
}

String _suffix(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot);
}

int _compareSegments(String a, String b) {
  final aSegments = a.split('/');
  final bSegments = b.split('/');
  for (var index = 0; index < aSegments.length && index < bSegments.length; index++) {
    final order = aSegments[index].compareTo(bSegments[index]);
    if (order != 0) return order;
  }
  return aSegments.length.compareTo(bSegments.length);
}
