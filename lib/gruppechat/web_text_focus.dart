// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Typing that stopped in a text field of the web app (1.1.61: "can't type
/// in the message field in Chrome on a PC").
///
/// With semantics on (accessibility.dart) the browser types into the
/// semantics tree's own text box for the focused field. When that box loses
/// the browser's focus, Flutter's web engine stops passing typing on, and it
/// only starts again when the field's semantics node changes. A click on
/// something that can be tapped but not focused, as a spoiler in a message,
/// reaches Flutter only as a semantics tap: the browser's focus leaves the
/// box, but the field keeps Flutter's focus and its blinking cursor, so
/// neither typing on nor clicking back in changes anything, and nothing gets
/// typed. Here the field then loses Flutter's focus for a frame and gets it
/// back, which makes the engine take the box up again.
///
/// TODO: drop once Flutter's engine (3.47.5 here) restarts typing when the
/// box gets the browser's focus back by itself.
library;

import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'web_text_focus_stub.dart'
    if (dart.library.js_interop) 'web_text_focus_browser.dart';

/// The semantics node of the field whose box lost the browser's focus while
/// the page kept it, until Flutter's focus moves or the field restarts.
int? _left;

bool _listening = false;

/// While a field restarts, its own focus changes are not news.
bool _restarting = false;

/// Counts the times a field's box got the browser's focus, so a loss it got
/// back from within the frame isn't remembered.
var _gotCount = 0;

/// Listens to the browser's focus and keys, in the web app.
void gruppechatWatchWebTextFocus() {
  watchTextFieldFocus(
    lost: gruppechatTextFieldLostDomFocus,
    got: gruppechatTextFieldGotDomFocus,
    typedOutside: gruppechatTypedOutsideTextField,
  );
}

/// The box of the field with semantics node [nodeId] lost the browser's
/// focus. Only news if, a frame later, Flutter still has the field focused:
/// when Flutter moves the focus itself (as a click on «Send» does), the
/// engine lets go of the box after the move. When the whole page lost it
/// (another window) Flutter parks and restores the focus itself.
Future<void> gruppechatTextFieldLostDomFocus({
  required int nodeId,
  required bool pageHasFocus,
}) async {
  if (!pageHasFocus || _restarting) return;
  if (!_listening) {
    _listening = true;
    // A real change of focus updates the node, which restarts typing
    FocusManager.instance.addListener(() {
      if (!_restarting) _left = null;
    });
  }
  final got = _gotCount;
  await _nextFrame();
  if (_restarting || got != _gotCount || !_stillFocusedTextField(nodeId)) {
    return;
  }
  _left = nodeId;
}

/// The box of the field with semantics node [nodeId] got the browser's
/// focus: clicked back into.
Future<void> gruppechatTextFieldGotDomFocus(int nodeId) async {
  _gotCount++;
  if (_left != nodeId) return;
  await _restart(nodeId);
}

/// A key that types (not Tab, Escape, arrows or shortcuts) was pressed
/// while no field's box has the browser's focus: someone typing on in the
/// field that shows the cursor. The keys typed while it starts over (a
/// frame or three) are lost; the rest arrive.
Future<void> gruppechatTypedOutsideTextField() async {
  if (_left case final nodeId?) await _restart(nodeId);
}

Future<void> _restart(int nodeId) async {
  _left = null;
  if (_restarting) return;
  _restarting = true;
  try {
    await _restartNow(nodeId);
  } finally {
    _restarting = false;
  }
}

Future<void> _restartNow(int nodeId) async {
  // After the frame, so the focus action the click sent has been handled
  await _nextFrame();
  if (!_stillFocusedTextField(nodeId)) return;
  final focus = FocusManager.instance.primaryFocus;
  final editable = _focusedEditable();
  if (focus == null || editable == null) return;
  // Single-line fields select everything as they get focus
  final selection = editable.textEditingValue.selection;
  focus.unfocus();
  await _nextFrame();
  if (_focusedEditable() != null ||
      !focus.canRequestFocus ||
      focus.context == null) {
    return;
  }
  focus.requestFocus();
  await _nextFrame();
  if (editable.mounted && focus.hasFocus && selection.isValid) {
    final controller = editable.widget.controller;
    if (selection.end <= controller.text.length) {
      controller.selection = selection;
    }
  }
}

/// The text field that has Flutter's focus, if any.
EditableTextState? _focusedEditable() => FocusManager
    .instance
    .primaryFocus
    ?.context
    ?.findAncestorStateOfType<EditableTextState>();

Future<void> _nextFrame() {
  SchedulerBinding.instance.scheduleFrame();
  return SchedulerBinding.instance.endOfFrame;
}

/// Whether Flutter still shows node [nodeId] as a focused text field.
bool _stillFocusedTextField(int nodeId) {
  // Cheap check first: mostly the focus has really moved on
  if (_focusedEditable() == null) return false;
  final node = _semanticsNode(nodeId);
  if (node == null) return false;
  final flags = node.getSemanticsData().flagsCollection;
  return flags.isTextField && flags.isFocused == Tristate.isTrue;
}

SemanticsNode? _semanticsNode(int id) {
  SemanticsNode? found;
  bool visitNode(SemanticsNode node) {
    if (node.id == id) {
      found = node;
      return false;
    }
    node.visitChildren(visitNode);
    return found == null;
  }

  void visitOwner(PipelineOwner owner) {
    if (found != null) return;
    final root = owner.semanticsOwner?.rootSemanticsNode;
    if (root != null) visitNode(root);
    owner.visitChildren(visitOwner);
  }

  visitOwner(RendererBinding.instance.rootPipelineOwner);
  return found;
}
