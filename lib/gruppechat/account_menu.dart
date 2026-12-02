// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/client_chooser_button.dart';
import 'package:material_ui/material_ui.dart';

/// The menu behind your own picture at the top of the chat list.
///
/// FluffyChat also lists every account logged in there, each with a pencil
/// for putting it in a "bundle" («Rediger pakker for denne kontoen»), and
/// «Legg til konto». In Gruppechat everyone has one account on our server,
/// so those are left out and the menu holds only what one person needs.
List<PopupMenuEntry<Object>> accountMenuEntries(BuildContext context) {
  final l10n = L10n.of(context);
  PopupMenuItem<Object> entry(
    SettingsAction action,
    Widget icon,
    String text,
  ) => PopupMenuItem(
    value: action,
    child: Row(children: [icon, const SizedBox(width: 18), Text(text)]),
  );
  return [
    entry(
      SettingsAction.newGroup,
      const Icon(Icons.group_add_outlined),
      l10n.createGroup,
    ),
    entry(
      SettingsAction.setStatus,
      const Icon(Icons.edit_outlined),
      l10n.setStatus,
    ),
    entry(
      SettingsAction.invite,
      Icon(Icons.adaptive.share_outlined),
      // Invite codes instead of a matrix.to link
      l10n.gruppechatInviteFriend,
    ),
    entry(
      SettingsAction.archive,
      const Icon(Icons.archive_outlined),
      l10n.archive,
    ),
    entry(
      SettingsAction.settings,
      const Icon(Icons.settings_outlined),
      l10n.settings,
    ),
  ];
}
