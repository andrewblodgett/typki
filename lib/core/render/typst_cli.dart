/// The Typst command-line compiler, which renders every card.
///
/// Typki is pinned to one Typst version (tool/typst_version), because a card's
/// stored SVG records which renderer made it: a different Typst would mark
/// every card stale.
library;

import 'dart:convert';
import 'dart:io';

/// The Typst version Typki is built and tested with. tool/typst_version holds
/// the same number for the scripts; a test keeps the two in step.
const pinnedTypstVersion = '0.15.0';

/// Names the variable that points Typki at a particular typst binary.
const typstPathVariable = 'TYPKI_TYPST';

/// Finds the typst binary: the one [typstPathVariable] names, else the one the
/// installer puts beside Typki, else the one tool/fetch_typst.sh puts in the
/// working directory's .typst folder (for development), else `typst` on PATH.
String locateTypst({
  Map<String, String>? environment,
  String? runningExecutable,
  String? workingDirectory,
}) {
  final named = (environment ?? Platform.environment)[typstPathVariable];
  if (named != null && named.isNotEmpty) return named;
  final candidates = [
    File(runningExecutable ?? Platform.resolvedExecutable).parent.uri.resolve('typst').toFilePath(),
    Directory(workingDirectory ?? Directory.current.path).uri.resolve('.typst/typst').toFilePath(),
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return 'typst';
}

/// What one run of `typst compile` produced: the first page as SVG, or
/// nothing when it failed, and Typst's messages either way.
class TypstOutput {
  const TypstOutput({required this.svg, required this.messages});

  final String? svg;

  /// Errors and warnings as Typst prints them for people: a block per message,
  /// with its location, the source line and any hints (see diagnostics.dart).
  final String messages;

  bool get ok => svg != null;
}

class TypstCli {
  const TypstCli(this.executable);

  /// A bare name found on PATH, or an absolute path: a compile runs in the
  /// library folder, where a relative path would point somewhere else.
  final String executable;

  /// The version this binary reports, like `0.15.0`, or null when it does not
  /// run at all.
  Future<String?> version() async {
    try {
      final result = await Process.run(executable, ['--version']);
      if (result.exitCode != 0) return null;
      return RegExp(r'^typst (\S+)').firstMatch(result.stdout as String)?.group(1);
    } on ProcessException {
      return null;
    }
  }

  /// Evaluates a Typst [expression] and returns its value as JSON, or null
  /// when it fails.
  Future<String?> evalJson(String expression) async {
    try {
      final result = await Process.run(executable, [
        '--color',
        'never',
        'eval',
        expression,
        '--format',
        'json',
        '--ignore-system-fonts',
      ], workingDirectory: Directory.systemTemp.path);
      return result.exitCode == 0 ? result.stdout as String : null;
    } on ProcessException {
      return null;
    }
  }

  /// Compiles [source] and returns its first page as SVG. Files the source
  /// reads are looked up under [root]; only the fonts in [fontDirectories] and
  /// Typst's own embedded fonts are used, never the system's, so a card renders
  /// the same on every computer.
  Future<TypstOutput> compileSvg(
    String source, {
    required String root,
    List<String> fontDirectories = const [],
  }) async {
    final process = await Process.start(executable, [
      '--color',
      'never',
      'compile',
      '-',
      '-',
      '--format',
      'svg',
      '--pages',
      '1',
      '--root',
      root,
      for (final directory in fontDirectories) ...['--font-path', directory],
      '--ignore-system-fonts',
    ], workingDirectory: root);
    process.stdin.add(utf8.encode(source));
    await process.stdin.close();
    final (svg, messages, exitCode) = await (
      process.stdout.transform(utf8.decoder).join(),
      process.stderr.transform(utf8.decoder).join(),
      process.exitCode,
    ).wait;
    return TypstOutput(svg: exitCode == 0 ? svg : null, messages: messages);
  }
}
