// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// When the chat loads older messages by itself (lib/gruppechat/history.dart).
// test/e2e/message_lifetime_test.dart has «Load more» after many messages
// disappeared.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

void main() {
  late Client client;
  late Room room;
  var n = 0;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = await prepareTestClient(loggedIn: true);
    room = Room(id: '!chat:example.invalid', client: client);
  });

  Event message() => Event(
    type: EventTypes.Message,
    content: {'msgtype': MessageTypes.Text, 'body': 'Hei'},
    eventId: '\$m${n++}',
    senderId: '@alice:example.invalid',
    originServerTs: DateTime(2026, 12, 5, 9, n),
    room: room,
  );
  // What a message that disappeared leaves: its removal, which doesn't show
  Event removal() => Event(
    type: EventTypes.Redaction,
    content: {'im.gruppechat.expired': true},
    eventId: '\$r${n++}',
    senderId: '@alice:example.invalid',
    originServerTs: DateTime(2026, 12, 5, 9, n),
    room: room,
  );
  // Newest first, as the timeline holds them
  Timeline timeline(List<Event> newestFirst) => Timeline(
    room: room,
    chunk: TimelineChunk(events: newestFirst),
  );

  test('loads by itself when nothing loaded shows', () {
    final t = timeline([for (var i = 0; i < 120; i++) removal()]);
    expect(t.events.where(gruppechatShowsInChat), isEmpty);
    expect(gruppechatLoadsHistoryBySelf(t), isTrue);
  });

  test('loads by itself when the oldest that shows is near the top', () {
    expect(
      gruppechatLoadsHistoryBySelf(
        timeline([
          for (var i = 0; i < 80; i++) removal(),
          message(),
          for (var i = 0; i < 10; i++) removal(),
        ]),
      ),
      isTrue,
    );
  });

  test('waits for scrolling when what shows reaches far back', () {
    expect(
      gruppechatLoadsHistoryBySelf(
        timeline([
          message(),
          for (var i = 0; i < 80; i++) removal(),
          message(),
          for (var i = 0; i < 60; i++) removal(),
        ]),
      ),
      isFalse,
    );
  });
}
