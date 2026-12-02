// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// The web app's tab shows how many messages are unread: «(2) Hanne Chat»,
/// with a red dot on its icon, as Facebook does.
library;

import 'dart:async';

import 'package:matrix/matrix.dart';

import 'unread_tab_stub.dart'
    if (dart.library.js_interop) 'unread_tab_browser.dart';

/// How many messages wait for the user across [client]'s chats, as the
/// chat list counts them: in a muted chat only those that mention them,
/// none in a silenced one, one for a chat marked unread and for an invite.
int gruppechatUnreadCount(Client client) {
  var count = 0;
  for (final room in client.rooms) {
    if (room.membership == Membership.invite) {
      count++;
      continue;
    }
    if (room.membership != Membership.join) continue;
    final messages = switch (room.pushRuleState) {
      PushRuleState.notify => room.notificationCount,
      PushRuleState.mentionsOnly => room.highlightCount,
      PushRuleState.dontNotify => 0,
    };
    count += messages > 0 ? messages : (room.markedUnread ? 1 : 0);
  }
  return count;
}

/// The tab's title with [unread] messages: «(2) Hanne Chat», or just the
/// app's name.
String gruppechatTabTitle(String appName, int unread) =>
    unread <= 0 ? appName : '(${unread > 99 ? '99+' : unread}) $appName';

/// Keeps the browser tab's title and icon in step with what is unread in
/// [client]. Does nothing outside the web app.
class GruppechatUnreadTab {
  final Client client;
  final String appName;
  StreamSubscription<SyncUpdate>? _syncs;
  String? _shown;

  GruppechatUnreadTab(this.client, this.appName);

  void start() {
    if (!unreadTabSupported) return;
    _syncs ??= client.onSync.stream.listen((_) => update());
    update();
  }

  /// Shows what is unread now. Again after every sync, as Flutter sets the
  /// title back to the app's name now and then.
  void update() {
    final unread = gruppechatUnreadCount(client);
    final title = gruppechatTabTitle(appName, unread);
    showInTab(title, dot: unread > 0, force: _shown != title);
    _shown = title;
  }

  void cancel() {
    _syncs?.cancel();
    _syncs = null;
    showInTab(appName, dot: false, force: true);
  }
}
