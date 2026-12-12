// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Only the web app types through the browser (web_text_focus_browser.dart).
void watchTextFieldFocus({
  required Future<void> Function({
    required int nodeId,
    required bool pageHasFocus,
  })
  lost,
  required void Function(int nodeId) got,
  required void Function() typedOutside,
}) {}
