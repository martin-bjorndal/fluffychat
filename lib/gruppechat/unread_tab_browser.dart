// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:math';

import 'package:universal_html/universal_html.dart' as web;

const unreadTabSupported = true;

/// The page's icons as they were, by their element.
final _icons = <web.LinkElement, String>{};

/// The icon with a red dot, once drawn.
String? _dotted;
bool? _dotShown;

/// Sets the tab's title, and puts a red dot on its icon while [dot]. The
/// title is set every time, as Flutter may have put its own back; the icon
/// only when [dot] changes or when [force]d.
void showInTab(String title, {required bool dot, bool force = false}) {
  if (web.document.title != title) web.document.title = title;
  if (!force && dot == _dotShown) return;
  _dotShown = dot;
  unawaited(_showDot(dot));
}

Future<void> _showDot(bool dot) async {
  final links = web.document.querySelectorAll('link[rel~="icon"]');
  for (final link in links.whereType<web.LinkElement>()) {
    _icons.putIfAbsent(link, () => link.href);
  }
  if (!dot) {
    _icons.forEach((link, href) => link.href = href);
    return;
  }
  final dotted = _dotted ??= await _drawDot();
  // Turned off while it was drawn
  if (dotted == null || _dotShown != true) return;
  for (final link in _icons.keys) {
    link.href = dotted;
  }
}

/// The app's icon with a red dot in its upper right corner, as a data URL.
Future<String?> _drawDot() async {
  try {
    final image = web.ImageElement(src: 'icons/Icon-48.png');
    await image.onLoad.first.timeout(const Duration(seconds: 10));
    const size = 64;
    final canvas = web.CanvasElement(width: size, height: size);
    final context = canvas.context2D;
    context.drawImageScaled(image, 0, 0, size, size);
    const r = size * 0.22;
    const center = size - r - 1.0;
    context
      ..beginPath()
      ..arc(center, r + 1, r + 3, 0, 2 * pi)
      ..fillStyle = '#ffffff'
      ..fill()
      ..beginPath()
      ..arc(center, r + 1, r, 0, 2 * pi)
      ..fillStyle = '#e53935'
      ..fill();
    return canvas.toDataUrl('image/png');
  } catch (_) {
    return null;
  }
}
