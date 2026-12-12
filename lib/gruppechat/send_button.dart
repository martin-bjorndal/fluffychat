// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The send button of the chat: a tap sends, and a long press (or a right
// click) asks how to send, with an effect or as a spoiler
// (lib/gruppechat/effects.dart). The long press is IconButton's own, as
// the voice message button's is: on a GestureDetector around it, the
// button's «Send» tooltip took the long press on a phone for itself, and
// the menu never opened.

import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

class GruppechatSendButton extends StatelessWidget {
  final VoidCallback onPressed;
  final VoidCallback onLongPress;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const GruppechatSendButton({
    required this.onPressed,
    required this.onLongPress,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    // One node for a screen reader: «Send», a tap and what a long press does
    return MergeSemantics(
      child: Semantics(
        onLongPressHint: l10n.gruppechatSendWithEffectOrSpoiler,
        child: GestureDetector(
          // Only the right click: a tap here in semantics would take the
          // tap a click in the web app comes as, and do nothing with it
          excludeFromSemantics: true,
          onSecondaryTap: onLongPress,
          child: IconButton(
            key: const Key('send_button'),
            tooltip: l10n.send,
            onPressed: onPressed,
            onLongPress: onLongPress,
            style: IconButton.styleFrom(
              backgroundColor: backgroundColor,
              foregroundColor: foregroundColor,
            ),
            icon: const Icon(Icons.send_outlined),
          ),
        ),
      ),
    );
  }
}
