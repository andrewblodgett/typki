/// What the Global page is doing: the header being edited, written to disk a
/// moment after typing stops, and a sample card rendered with it.
library;

import 'package:flutter/widgets.dart';

import '../core/card_service.dart';
import '../core/library/store.dart';
import '../core/render/diagnostics.dart';
import '../core/typst_syntax/catalog.dart';
import 'background.dart';
import 'editor/editor_field.dart';
import 'editor/typst_controller.dart';
import 'preview.dart';
import 'themes.dart';

const headerWriteDelay = Duration(milliseconds: 250);

const sampleFront = r'*Define* a compact set $K subset RR$.';
const sampleBack = r'''$K$ is *compact* if every open cover of $K$ has a finite subcover:
$ K subset.eq union.big_(i in I) U_i ==> K subset.eq U_(i_1) union dots.c union U_(i_n) $''';

class GlobalSession extends ChangeNotifier {
  GlobalSession({required this.service, required this.catalog, required TypkiTheme theme})
    : header = TypstController(theme: theme) {
    _render = Coalescer(_renderJob, onDone: _onRendered, onError: _onRenderCrashed);
    _writeTimer = Debouncer(headerWriteDelay, flushWrites);
    var last = header.text;
    header.addListener(() {
      if (header.text == last) return;
      last = header.text;
      _onHeaderEdited();
    });
    reloadFromDisk();
  }

  final CardService service;
  final Catalog Function() catalog;
  final TypstController header;
  final headerFocus = FocusNode(debugLabel: 'header');

  String _sampleFront = sampleFront;
  String _sampleBack = sampleBack;
  SideImage frontImage = const SideImage();
  SideImage backImage = const SideImage();
  FieldMessage message = const FieldMessage();
  bool phone = false;
  bool _loading = false;
  bool _writePending = false;
  late final Coalescer<CardRender> _render;
  late final Debouncer _writeTimer;

  Library get library => service.library;

  set theme(TypkiTheme theme) => header.theme = theme;

  /// Shows the card being written as the sample, or the stock one when that
  /// is empty.
  void setSample(String front, String back) {
    final empty = front.trim().isEmpty && back.trim().isEmpty;
    _sampleFront = empty ? sampleFront : front;
    _sampleBack = empty ? sampleBack : back;
    requestRender();
  }

  void reloadFromDisk() {
    String text;
    try {
      text = library.readHeader();
    } on HeaderMissingError {
      text = '';
    }
    if (header.text != text) {
      _loading = true;
      header.text = text;
      _loading = false;
    }
    requestRender();
  }

  void _onHeaderEdited() {
    if (_loading) return;
    _writePending = true;
    _writeTimer.start();
  }

  /// Writes the header now if an edit is waiting. True when it wrote.
  bool flushWrites() {
    _writeTimer.stop();
    if (!_writePending) return false;
    _writePending = false;
    library.writeHeader(header.text);
    requestRender();
    return true;
  }

  /// The header changed on disk. While it is being edited here the file is
  /// this page's own write, so only the sample is rendered again.
  void onLibraryChanged() {
    if (_writePending) return;
    if (headerFocus.hasFocus) {
      requestRender();
    } else {
      reloadFromDisk();
    }
  }

  void requestRender() => _render.request();

  Future<CardRender> _renderJob() {
    final (front, back) = (_sampleFront, _sampleBack);
    return service.render(front, back);
  }

  void _onRendered(CardRender cardRender) {
    frontImage = frontImage.next(cardRender.front.svg);
    backImage = backImage.next(cardRender.back.svg);
    final diagnostics = <Diagnostic>[...cardRender.front.diagnostics];
    for (final diagnostic in cardRender.back.diagnostics) {
      if (!diagnostics.any((seen) => seen.describe() == diagnostic.describe())) {
        diagnostics.add(diagnostic);
      }
    }
    // An error in header.typ is in this editor's own text.
    final inHeader = [
      for (final diagnostic in diagnostics)
        if (diagnostic.file == headerFileLabel)
          Diagnostic(
            severity: diagnostic.severity,
            message: diagnostic.message,
            hints: diagnostic.hints,
            line: diagnostic.line,
            column: diagnostic.column,
          ),
    ];
    final unplaced = [
      for (final diagnostic in diagnostics)
        if (diagnostic.file == null && diagnostic.line == null) diagnostic,
    ];
    header.diagnostics = inHeader;
    message = FieldMessage.fromDiagnostics([...inHeader, ...unplaced]);
    notifyListeners();
  }

  void _onRenderCrashed(Object error) {
    message = FieldMessage.problem('$error');
    notifyListeners();
  }

  void setPhone(bool on) {
    phone = on;
    notifyListeners();
  }

  @override
  void dispose() {
    _writeTimer.stop();
    _render.close();
    header.dispose();
    headerFocus.dispose();
    super.dispose();
  }
}
