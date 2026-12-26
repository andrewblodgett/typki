/// The Browse page: a search box and Typki's cards as tiles, newest first.
/// Double-click or Return opens a card in Capture; Delete or the right-click
/// menu deletes it, after asking.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/card_service.dart';
import 'browse_session.dart';
import 'capture_page.dart';
import 'preview.dart';

const thumbnailWidth = 320.0;
const thumbnailHeight = 150.0;
const thumbnailPixelsPerPoint = 1.2;
const tilePadding = 14.0;
const tileCaptionHeight = 34.0;
const tileWidth = thumbnailWidth + 2 * tilePadding;
const tileHeight = thumbnailHeight + 2 * tilePadding + tileCaptionHeight;
const loadMoreMargin = 400.0;
const staleMarker = 'stale';

/// What a tile says under its card: deck, tags, and whether it is stale.
String tileCaption(CardSummary summary) => [
  if (summary.card.deckName.isNotEmpty) summary.card.deckName,
  if (summary.card.tags.isNotEmpty) summary.card.tags.join(' '),
  if (summary.stale) staleMarker,
].join(' · ');

class BrowsePage extends StatefulWidget {
  const BrowsePage({
    super.key,
    required this.session,
    required this.onOpen,
    required this.onDelete,
  });

  final BrowseSession session;
  final void Function(int noteId) onOpen;
  final void Function(int noteId) onDelete;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  final _scroll = ScrollController();
  int _columns = 1;

  BrowseSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeLoadMore);
    _session.searchFocus.onKeyEvent = _onSearchKey;
    _session.cardsFocus.onKeyEvent = _onCardsKey;
  }

  @override
  void dispose() {
    _session.searchFocus.onKeyEvent = null;
    _session.cardsFocus.onKeyEvent = null;
    _scroll.dispose();
    super.dispose();
  }

  void _maybeLoadMore() {
    final position = _scroll.position;
    if (position.maxScrollExtent - position.pixels <= loadMoreMargin) _session.loadMore();
  }

  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _session.cards.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _session.cardsFocus.requestFocus();
      if (_session.selected == null) _session.select(0);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _session.search();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onCardsKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _session.cards.isEmpty) return KeyEventResult.ignored;
    final selected = _session.selected ?? 0;
    final last = _session.cards.length - 1;
    int? moveTo;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        moveTo = selected + 1;
      case LogicalKeyboardKey.arrowLeft:
        moveTo = selected - 1;
      case LogicalKeyboardKey.arrowDown:
        moveTo = selected + _columns;
      case LogicalKeyboardKey.arrowUp:
        if (selected < _columns) {
          _session.searchFocus.requestFocus();
          return KeyEventResult.handled;
        }
        moveTo = selected - _columns;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        widget.onOpen(_session.cards[selected].card.noteId);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        _confirmDelete(_session.cards[selected].card.noteId);
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
    _session.select(moveTo.clamp(0, last));
    _scrollToSelected();
    return KeyEventResult.handled;
  }

  void _scrollToSelected() {
    final selected = _session.selected;
    if (selected == null || !_scroll.hasClients) return;
    final top = (selected ~/ _columns) * tileHeight;
    final position = _scroll.position;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (top + tileHeight > position.pixels + position.viewportDimension) {
      _scroll.jumpTo(
        (top + tileHeight - position.viewportDimension).clamp(0, position.maxScrollExtent),
      );
    }
  }

  Future<void> _confirmDelete(int noteId) async {
    final answer = await ask(
      context,
      title: 'Delete card',
      detail: 'Delete this card from Anki? Its review history is deleted with it.',
      answers: ['Cancel', 'Delete'],
      defaultAnswer: 1,
    );
    if (answer == 1) {
      widget.onDelete(noteId);
      _session.cardsFocus.requestFocus();
    }
  }

  void _showMenu(int index, Offset position) {
    _session.select(index);
    final noteId = _session.cards[index].card.noteId;
    showMenuAt(context, position, [
      [
        MenuItem('Open', () => widget.onOpen(noteId)),
        MenuItem('Delete', () => _confirmDelete(noteId)),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) => Padding(
        padding: pagePadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: BoxedField(
                    controller: _session.query,
                    focusNode: _session.searchFocus,
                    hint: 'Search',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    _session.summary,
                    key: const ValueKey('summary'),
                    style: look.type.text.copyWith(color: look.colors.detail),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Focus(
                focusNode: _session.cardsFocus,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _columns = (constraints.maxWidth / tileWidth).floor().clamp(1, 100);
                    return GridView.builder(
                      controller: _scroll,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _columns,
                        mainAxisExtent: tileHeight,
                      ),
                      itemCount: _session.cards.length,
                      itemBuilder: (context, index) => _tile(index),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(int index) {
    final look = Look.of(context);
    final summary = _session.cards[index];
    final selected = index == _session.selected;
    return Clickable(
      key: ValueKey('card-${summary.card.noteId}'),
      canFocus: false,
      onTap: () {
        _session.select(index);
        _session.cardsFocus.requestFocus();
      },
      onDoubleTap: () => widget.onOpen(summary.card.noteId),
      onSecondaryTap: (position) => _showMenu(index, position),
      builder: (context, hovered, _) => Container(
        margin: const EdgeInsets.all(5),
        padding: const EdgeInsets.all(tilePadding - 5),
        decoration: BoxDecoration(
          color: look.cardBackground,
          borderRadius: BorderRadius.circular(look.corners.panel),
          border: Border.all(
            color: selected ? look.colors.accent : (hovered ? look.colors.detail : clear),
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: ClipRect(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SvgSide(
                      svg: summary.card.frontSvg,
                      maxWidth: double.infinity,
                      scale: thumbnailPixelsPerPoint,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: tileCaptionHeight,
              child: Center(
                child: Text(
                  tileCaption(summary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: selected
                      ? look.type.text
                      : look.type.text.copyWith(color: look.colors.detail),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
