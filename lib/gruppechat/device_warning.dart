// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

// The warning that one of your devices is not verified. The chat list shows
// it as a snack bar after the first sync, and a snack bar follows you into
// a chat, where it sat over the message field for up to 15 seconds. Opening
// a chat closes it, and while a chat is open it waits until the last chat
// closes: the web app opens the chat before the first sync when it reloads
// in a chat (chat.dart calls gruppechatChatOpened and gruppechatChatClosed).

/// Whether [client]'s own account has a device that is neither verified nor
/// blocked, which the chat list warns about.
bool gruppechatHasUnverifiedDevice(Client client) =>
    client.userDeviceKeys[client.userID!]?.deviceKeys.values.any(
      (device) => !device.verified && !device.blocked,
    ) ??
    false;

ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _warning;
var _visible = false;
var _closeWhenVisible = false;
var _openChats = 0;
void Function()? _waiting;

/// Shows the device warning that [build] makes with [messenger]. [build]
/// gets the callback to pass as the snack bar's `onVisible`.
void gruppechatShowDeviceWarning(
  ScaffoldMessengerState messenger,
  SnackBar Function(VoidCallback onVisible) build,
) {
  if (_openChats > 0) {
    _waiting = () {
      if (messenger.mounted) gruppechatShowDeviceWarning(messenger, build);
    };
    return;
  }
  _visible = false;
  _closeWhenVisible = false;
  final controller = messenger.showSnackBar(
    build(() {
      _visible = true;
      if (_closeWhenVisible) gruppechatCloseDeviceWarning();
    }),
  );
  _warning = controller;
  controller.closed.whenComplete(() {
    if (_warning == controller) _warning = null;
  });
}

/// Closes the device warning if it is on screen, or as soon as it shows
/// when another snack bar is still ahead of it in the queue.
void gruppechatCloseDeviceWarning() {
  final warning = _warning;
  if (warning == null) return;
  if (!_visible) {
    _closeWhenVisible = true;
    return;
  }
  _warning = null;
  warning.close();
}

/// The chat page calls this as it opens (ChatController.initState).
void gruppechatChatOpened() {
  _openChats++;
  gruppechatCloseDeviceWarning();
}

/// The chat page calls this as it closes (ChatController.dispose). When the
/// last chat closes, a warning that waited shows.
void gruppechatChatClosed() {
  if (_openChats > 0) _openChats--;
  if (_openChats > 0) return;
  final waiting = _waiting;
  _waiting = null;
  // Not while the chat page is being taken down
  if (waiting != null) scheduleMicrotask(waiting);
}
