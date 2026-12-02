// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tor Helge: the web app's tab shows how many messages are unread, as
// «(2) Hanne Chat» with a red dot on the icon, like Facebook. The dot and
// the title in a real browser can only be seen there; this is the count.

@Timeout(Duration(minutes: 3))
library;

import 'package:fluffychat/gruppechat/unread_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('The unread count in the tab', skip: skipWithoutTestServer, () {
    late Client bob;
    late Client carol;

    setUpAll(() async {
      bob = await logIn('bob');
      carol = await logIn('carol');
    });
    tearDownAll(logOutEveryone);

    test(
      'counts new messages to her, and none once she has read them',
      () async {
        final (bobChat, carolChat) = await directChat(bob, carol);
        final carolTimeline = await carolChat.getTimeline();
        // What earlier tests left unread elsewhere
        final before = gruppechatUnreadCount(carol);

        await bobChat.sendTextEvent('Hei!');
        final last = await bobChat.sendTextEvent('Er du der?');
        await eventually(
          'two more unread',
          () => gruppechatUnreadCount(carol) == before + 2,
        );
        expect(
          gruppechatTabTitle('Hanne Chat', gruppechatUnreadCount(carol)),
          '(${before + 2}) Hanne Chat',
        );

        // A silenced chat counts nothing
        await carolChat.setPushRuleState(PushRuleState.dontNotify);
        await eventually(
          'the chat is silenced',
          () => gruppechatUnreadCount(carol) == before,
        );
        await carolChat.setPushRuleState(PushRuleState.notify);

        // She reads it
        final event = await arrives(
          carolTimeline,
          'his last message',
          (e) => e.eventId == last,
        );
        await carolTimeline.setReadMarker(eventId: event.eventId, public: true);
        await eventually(
          'nothing more unread',
          () => gruppechatUnreadCount(carol) == before,
        );
      },
    );

    test('the title has the count, and only the name with none', () {
      expect(gruppechatTabTitle('Hanne Chat', 0), 'Hanne Chat');
      expect(gruppechatTabTitle('Hanne Chat', 3), '(3) Hanne Chat');
      expect(gruppechatTabTitle('Hanne Chat', 250), '(99+) Hanne Chat');
    });
  });
}
