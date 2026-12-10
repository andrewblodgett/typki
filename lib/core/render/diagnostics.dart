/// Typst's errors and warnings, turned into locations a writer recognizes: a
/// line in the card, a line in header.typ, or another file in the library.
library;

import 'dart:io';

import '../domain/preamble.dart';

enum Severity { error, warning }

/// How Typst names the source it read from stdin, which is the card.
const cardSourceName = '<stdin>';
const headerFileLabel = 'header.typ';

final _blockStart = RegExp(r'^(error|warning): (.*)$');
final _location = RegExp(r'┌─ (.+):(\d+):(\d+)\s*$');
final _hint = RegExp(r'^\s*= hint: (.*)$');

class Diagnostic {
  const Diagnostic({
    required this.severity,
    required this.message,
    this.hints = const [],
    this.file,
    this.line,
    this.column,
  });

  final Severity severity;
  final String message;
  final List<String> hints;

  /// The file the problem is in, relative to the library, or null for the
  /// card itself.
  final String? file;

  /// Where in [file] (or the card), counting lines and columns from 1.
  final int? line;
  final int? column;

  bool get inCard => file == null && line != null;

  /// One line, like `header.typ:2:5: error: unclosed delimiter`.
  String describe() {
    final location = line == null ? (file ?? '') : '${file ?? 'card'}:$line:$column';
    final prefix = location.isEmpty ? '' : '$location: ';
    return '$prefix${severity.name}: $message';
  }

  @override
  String toString() => describe();
}

class _RawBlock {
  _RawBlock(this.severity, this.message);

  final Severity severity;
  final String message;
  final hints = <String>[];
  String? path;
  int? line;
  int? column;
}

/// Reads Typst's [text] into diagnostics. Typst counts the card's lines from
/// the start of the whole preamble, so [preambleLineCount] turns them back into
/// lines of the card, or of the header when the problem is in the header. Lines
/// that are not messages, like Typst's progress while downloading a package,
/// are skipped. When [text] holds no message at all, the result is
/// [fallbackMessage] if there is one (for a compile that failed), else nothing.
List<Diagnostic> parseDiagnostics(
  String text, {
  String? fallbackMessage,
  Severity severity = Severity.error,
  required int preambleLineCount,
  required Directory libraryRoot,
}) {
  final blocks = <_RawBlock>[];
  for (final line in text.split('\n')) {
    if (_blockStart.firstMatch(line) case final start?) {
      final blockSeverity = start.group(1) == 'warning' ? Severity.warning : Severity.error;
      blocks.add(_RawBlock(blockSeverity, start.group(2)!));
      continue;
    }
    if (blocks.isEmpty) continue;
    final current = blocks.last;
    if (_location.firstMatch(line) case final location? when current.path == null) {
      current
        ..path = location.group(1)
        ..line = int.parse(location.group(2)!)
        // Typst prints columns counted from 0.
        ..column = int.parse(location.group(3)!) + 1;
      continue;
    }
    if (_hint.firstMatch(line) case final hint?) current.hints.add(hint.group(1)!);
  }
  if (blocks.isEmpty) {
    return [if (fallbackMessage != null) Diagnostic(severity: severity, message: fallbackMessage)];
  }
  return [for (final block in blocks) _toDiagnostic(block, preambleLineCount, libraryRoot)];
}

Diagnostic _toDiagnostic(_RawBlock block, int preambleLineCount, Directory libraryRoot) {
  final hints = List<String>.unmodifiable(block.hints);
  final (path, line) = (block.path, block.line);
  if (path == null || line == null) {
    return Diagnostic(severity: block.severity, message: block.message, hints: hints);
  }
  if (path == cardSourceName) {
    final cardLine = line - preambleLineCount;
    if (cardLine < 1) {
      final headerLine = line - cardPageSetupLines;
      return Diagnostic(
        severity: block.severity,
        message: block.message,
        hints: hints,
        file: headerFileLabel,
        line: headerLine < 1 ? 1 : headerLine,
        column: block.column,
      );
    }
    return Diagnostic(
      severity: block.severity,
      message: block.message,
      hints: hints,
      line: cardLine,
      column: block.column,
    );
  }
  return Diagnostic(
    severity: block.severity,
    message: block.message,
    hints: hints,
    file: relativeLocation(path, libraryRoot),
    line: line,
    column: block.column,
  );
}

/// [rawPath] relative to the library when it is inside it. Typst runs in the
/// library folder, so it prints most paths relative to it already.
String relativeLocation(String rawPath, Directory libraryRoot) {
  final root = libraryRoot.absolute.uri;
  final resolved = root.resolve(rawPath).normalizePath();
  final rootPath = root.path.endsWith('/') ? root.path : '${root.path}/';
  return resolved.path.startsWith(rootPath)
      ? Uri.decodeComponent(resolved.path.substring(rootPath.length))
      : rawPath;
}
