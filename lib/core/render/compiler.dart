/// Rendering one side of a card: the header and the card's source compiled
/// together into an SVG, or the reasons it could not be.
library;

import 'dart:async';
import 'dart:io';

import '../domain/preamble.dart';
import 'diagnostics.dart';
import 'plain_text.dart';
import 'svg_postprocess.dart';
import 'typst_cli.dart';

/// Bumped when Typki changes what it does to Typst's output, so every card is
/// re-rendered.
const renderPipelineVersion = 3;

/// What a card records as its renderer, so a new Typst or pipeline marks it
/// stale.
String rendererVersionFor(String typstVersion) =>
    'typst-cli-$typstVersion+typki-$renderPipelineVersion';

class SideRender {
  const SideRender({required this.svg, required this.diagnostics, required this.plainText});

  /// The stored form of the side, or null when it failed to compile.
  final String? svg;
  final List<Diagnostic> diagnostics;
  final String plainText;

  bool get ok => svg != null;

  List<Diagnostic> get errors => [
    for (final diagnostic in diagnostics)
      if (diagnostic.severity == Severity.error) diagnostic,
  ];
}

class TypstMissingError implements Exception {
  const TypstMissingError(this.executable);

  final String executable;

  @override
  String toString() =>
      'Typki needs Typst $pinnedTypstVersion, but $executable does not run. '
      'Reinstall Typki, or point $typstPathVariable at a typst binary.';
}

class Renderer {
  Renderer._(this.typst, this.libraryRoot, this.fontDirectories, this.rendererVersion);

  /// A renderer using [typst], or [TypstMissingError] when it does not run.
  static Future<Renderer> start(
    TypstCli typst, {
    required Directory libraryRoot,
    required List<Directory> fontDirectories,
  }) async {
    final version = await typst.version();
    if (version == null) throw TypstMissingError(typst.executable);
    return Renderer._(typst, libraryRoot, fontDirectories, rendererVersionFor(version));
  }

  final TypstCli typst;
  final Directory libraryRoot;
  final List<Directory> fontDirectories;
  final String rendererVersion;

  /// The compile running now, so compiles run one at a time, as they did in
  /// the Python app: a deck re-render never starves the live preview of CPU.
  Future<void> _previous = Future.value();

  Future<SideRender> renderSide(String source, Preamble preamble) {
    final result = _previous.then((_) => _render(source, preamble));
    _previous = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<SideRender> _render(String source, Preamble preamble) async {
    final plainText = plainTextFromSource(source);
    final output = await typst.compileSvg(
      preamble.wrap(source),
      root: libraryRoot.path,
      fontDirectories: [
        for (final directory in fontDirectories)
          if (directory.existsSync()) directory.path,
      ],
    );
    final diagnostics = parseDiagnostics(
      output.messages,
      fallbackMessage: output.ok ? null : 'Typst failed without saying why',
      preambleLineCount: preamble.lineCount,
      libraryRoot: libraryRoot,
    );
    final svg = output.svg;
    return SideRender(
      svg: svg == null ? null : postprocessSvg(svg, plainText),
      diagnostics: diagnostics,
      plainText: plainText,
    );
  }
}
