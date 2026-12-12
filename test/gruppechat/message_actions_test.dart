// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/message_actions.dart';
import 'package:fluffychat/gruppechat/quick_reaction_setting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

void main() {
  late Client client;
  late Room room;

  setUp(() async {
    client = await prepareTestClient(loggedIn: true);
    room = Room(id: '!room:example.invalid', client: client);
  });

  Event message({
    String? sender,
    String msgtype = MessageTypes.Text,
    EventStatus status = EventStatus.synced,
    String type = EventTypes.Message,
    bool redacted = false,
  }) => Event(
    content: {'msgtype': msgtype, 'body': 'Hei'},
    type: type,
    unsigned: redacted
        ? {
            'redacted_because': {
              'event_id': r'$redaction',
              'sender': sender ?? client.userID!,
              'type': EventTypes.Redaction,
              'content': {},
              'origin_server_ts': 0,
            },
          }
        : null,
    eventId: r'$message',
    senderId: sender ?? client.userID!,
    originServerTs: DateTime(2026, 10, 30),
    room: room,
    status: status,
  );

  test('double tapping your own sent text message edits it', () {
    expect(message().doubleTapAction, GruppechatDoubleTap.edit);
  });

  test("double tapping reacts only to other people's messages", () {
    const alice = '@alice:example.invalid';
    expect(message(sender: alice).doubleTapAction, GruppechatDoubleTap.react);
    expect(
      message(sender: alice, msgtype: MessageTypes.Image).doubleTapAction,
      GruppechatDoubleTap.react,
    );
    // Your own other messages get neither an edit nor a heart from you
    expect(
      message(msgtype: MessageTypes.Image).doubleTapAction,
      GruppechatDoubleTap.none,
    );
    expect(
      message(status: EventStatus.sending).doubleTapAction,
      GruppechatDoubleTap.none,
    );
  });

  test('deleted and unreadable messages get no heart', () {
    const alice = '@alice:example.invalid';
    expect(
      message(sender: alice, type: EventTypes.Encrypted).doubleTapAction,
      GruppechatDoubleTap.none,
    );
    expect(
      message(sender: alice, redacted: true).doubleTapAction,
      GruppechatDoubleTap.none,
    );
  });

  group('quick reaction in the web app', () {
    final key = AppSettings.doubleTapToReact.key;

    Future<SharedPreferences> store(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      return SharedPreferences.getInstance();
    }

    test('is turned on once, even where it started off', () async {
      final prefs = await store({key: false});
      await gruppechatTurnOnQuickReaction(
        prefs,
        isWeb: true,
        doubleTapToReactKey: key,
      );
      expect(prefs.getBool(key), isTrue);

      // Turned off again by the user, it stays off
      await prefs.setBool(key, false);
      await gruppechatTurnOnQuickReaction(
        prefs,
        isWeb: true,
        doubleTapToReactKey: key,
      );
      expect(prefs.getBool(key), isFalse);
    });

    test('leaves the phone app as it is', () async {
      final prefs = await store({key: false});
      await gruppechatTurnOnQuickReaction(
        prefs,
        isWeb: false,
        doubleTapToReactKey: key,
      );
      expect(prefs.getBool(key), isFalse);
    });
  });
}
