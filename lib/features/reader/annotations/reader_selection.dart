import 'package:flutter/widgets.dart';

import 'annotation_painting.dart';

/// What the reader has selected on a Read-mode surface.
///
/// Two flavours share one object:
///  * a fresh selection (`highlightId == null`) — a word range with drag
///    handles, made by a long-press;
///  * an existing highlight being edited (`highlightId != null`) — opened by
///    tapping it; its range is the highlight's own and it has no handles.
class ReaderSelection extends ChangeNotifier {
  TokenRange? _range;
  int? _highlightId;
  bool _menuHidden = false;

  TokenRange? get range => _range;

  /// The highlight being edited, when the selection is one.
  int? get highlightId => _highlightId;

  bool get isActive => _range != null;
  bool get isEditing => _highlightId != null;

  /// Whether the action pill shows: hidden while a handle is being dragged
  /// or the page is moving, exactly like the system text menus.
  bool get menuVisible => _range != null && !_menuHidden;

  void select(TokenRange range, {int? highlightId}) {
    if (range == _range && highlightId == _highlightId && !_menuHidden) {
      return;
    }
    _range = range;
    _highlightId = highlightId;
    _menuHidden = false;
    notifyListeners();
  }

  /// Moves a fresh selection's edges (handle drags keep editing off).
  void extend(TokenRange range) {
    if (range == _range) return;
    _range = range;
    notifyListeners();
  }

  set menuHidden(bool hidden) {
    if (hidden == _menuHidden) return;
    _menuHidden = hidden;
    notifyListeners();
  }

  void clear() {
    if (_range == null && _highlightId == null) return;
    _range = null;
    _highlightId = null;
    _menuHidden = false;
    notifyListeners();
  }
}

/// What a surface needs from the reader around it to act on a selection.
class AnnotationHost {
  const AnnotationHost({required this.onSearch, this.onSelectionStarted});

  /// Opens the book search prefilled with [query].
  final void Function(String query) onSearch;

  /// A selection began — the host tucks its chrome away so the page and
  /// the menu have the screen to themselves.
  final VoidCallback? onSelectionStarted;
}

/// The word range a long-press-and-drag covers: from the word first
/// pressed ([anchor]) to the word now under the finger, either direction.
TokenRange rangeBetween(int anchor, int current) => current >= anchor
    ? TokenRange(anchor, current + 1)
    : TokenRange(current, anchor + 1);

/// A fresh selection after dragging one handle to the word [token]: the
/// other edge stays put and the selection never shrinks below one word.
TokenRange dragHandle(TokenRange range, {required bool start, required int token}) {
  if (start) {
    final s = token.clamp(0, range.end - 1);
    return TokenRange(s, range.end);
  }
  final e = (token + 1).clamp(range.start + 1, 1 << 30);
  return TokenRange(range.start, e);
}
