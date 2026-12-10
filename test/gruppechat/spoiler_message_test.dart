// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// A spoiler in a whole message, as the chat shows it: tapping it opens it
// and does not select the message. In 1.1.58 the spoiler had no tap of its
// own for screen readers, so in the web app, which always has them on
// (lib/gruppechat/accessibility.dart), a tap on one's own spoiler went to
// the message around it and selected the message instead.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/message.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

void main() {
  late Client client;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = await prepareTestClient(loggedIn: true);
  });

  for (final own in [true, false]) {
    testWidgets('tapping a spoiler in ${own ? 'your own' : 'someone else\'s'} '
        'message opens it', (tester) async {
      final semantics = tester.ensureSemantics();
      final room = client.rooms.firstWhere(
        (room) => room.membership == Membership.join,
      );
      final event = Event(
        eventId: '\$spoiler',
        senderId: own ? client.userID! : '@bob:example.invalid',
        type: EventTypes.Message,
        content: {
          'msgtype': MessageTypes.Text,
          'body': '||Kari vinn||',
          'format': 'org.matrix.custom.html',
          'formatted_body': '<span data-mx-spoiler="">Kari vinn</span>',
        },
        room: room,
        originServerTs: DateTime.now(),
      );
      // A message just before from the same sender: no avatar beside this
      // one, which would look up the sender's presence
      final before = Event(
        eventId: '\$before',
        senderId: event.senderId,
        type: EventTypes.Message,
        content: {'msgtype': MessageTypes.Text, 'body': 'Hei'},
        room: room,
        originServerTs: event.originServerTs.subtract(
          const Duration(seconds: 10),
        ),
      );
      var selected = 0;
      final scrollController = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('nb'),
          localizationsDelegates: const [
            ...L10n.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: L10n.supportedLocales,
          builder: (context, child) =>
              Matrix(clients: [client], store: AppSettings.store, child: child),
          home: Scaffold(
            body: ListView(
              controller: scrollController,
              children: [
                Message(
                  event,
                  previousEvent: before,
                  bigEmojis: const {},
                  onSelect: (_) => selected++,
                  onInfoTab: (_) {},
                  scrollToEventId: (_) {},
                  onSwipe: () {},
                  onEdit: () {},
                  onMention: () {},
                  singleSelected: false,
                  timeline: Timeline(
                    room: room,
                    chunk: TimelineChunk(events: [event]),
                  ),
                  scrollController: scrollController,
                  colors: const [Colors.purple, Colors.blue],
                  enterThread: null,
                ),
              ],
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 30 && find.byKey(const Key('spoiler_closed')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // As the web app gets a tap: through the screen reader's node
      tester.semantics.tap(
        find.semantics.byLabel(RegExp('Spoiler. trykk for å lese')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('spoiler_open')), findsOneWidget);
      expect(selected, 0);
      // And with a finger
      await tester.tap(find.byKey(const Key('spoiler_open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('spoiler_closed')), findsOneWidget);
      expect(selected, 0);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
