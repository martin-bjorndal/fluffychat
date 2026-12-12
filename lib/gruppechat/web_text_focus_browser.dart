// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:js_interop';

import 'package:universal_html/universal_html.dart' as web;

/// Whether the page has the browser's focus (not another window).
@JS('document.hasFocus')
external bool _pageHasFocus();

/// The semantics node of [target], if it is the box a text field types
/// into: an element with `data-semantics-role="text-field"` inside
/// `<flt-semantics id="flt-semantic-node-N">` (Flutter 3.47.5's engine).
/// Anything else, or an id that doesn't parse, is null.
int? _textFieldNode(web.EventTarget? target) {
  if (target is! web.Element) return null;
  if (target.getAttribute('data-semantics-role') != 'text-field') return null;
  final id = target.closest('flt-semantics')?.id ?? '';
  const prefix = 'flt-semantic-node-';
  if (!id.startsWith(prefix)) return null;
  return int.tryParse(id.substring(prefix.length));
}

/// Whether [event] would type in a text field: a character, Backspace,
/// Delete or Enter, without Ctrl, Alt or Meta.
bool _types(web.KeyboardEvent event) {
  if (event.ctrlKey || event.altKey || event.metaKey) return false;
  final key = event.key ?? '';
  return key.length == 1 ||
      const {'Backspace', 'Delete', 'Enter'}.contains(key);
}

/// Tells when a field's box loses and gets the browser's focus, and when a
/// key that types is pressed while the focus is on the Flutter view itself.
void watchTextFieldFocus({
  required Future<void> Function({
    required int nodeId,
    required bool pageHasFocus,
  })
  lost,
  required void Function(int nodeId) got,
  required void Function() typedOutside,
}) {
  web.document.addEventListener('focusout', (event) {
    final node = _textFieldNode(event.target);
    if (node == null) return;
    lost(nodeId: node, pageHasFocus: _pageHasFocus());
  }, true);
  web.document.addEventListener('focusin', (event) {
    final node = _textFieldNode(event.target);
    if (node != null) got(node);
  }, true);
  web.document.addEventListener('keydown', (event) {
    if (event is! web.KeyboardEvent || !_types(event)) return;
    // Only with the browser's focus outside the semantics tree (on the
    // Flutter view itself, where a click on a spoiler leaves it), not on
    // another control someone reached with the keyboard
    final active = web.document.activeElement;
    if (active != null && active.closest('flt-semantics') != null) return;
    typedOutside();
  }, true);
}
