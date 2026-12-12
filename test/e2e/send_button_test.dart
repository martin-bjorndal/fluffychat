// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The send button (lib/gruppechat/send_button.dart) in the web app: alice
// writes to bob and clicks «Send», and bob gets the message.
//
// Bug: in Chrome on a PC and Safari on an iPhone the button often did
// nothing, while Enter sent. The web app has semantics on from the start
// (lib/gruppechat/accessibility.dart), so the browser's click mostly
// reaches the button as a semantics tap, and the right-click detector
// around the button took that tap with nothing to do. Here the click comes
// as the web app gets it, through the button's semantics node. A real
// browser and a real phone can't run here.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:fluffychat/gruppechat/send_button.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('The send button', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Room aliceChat;
    late Timeline bobTimeline;

    setUpAll(() async {
      // Widget tests block the network; these talk to the test server
      HttpOverrides.global = null;
      alice = await logIn('alice');
      bob = await logIn('bob');
      final (a, b) = await directChat(alice, bob);
      aliceChat = a;
      bobTimeline = await b.getTimeline();
    });
    tearDownAll(logOutEveryone);

    // What alice typed, and what each click on «Send» sent of it
    final text = 'Sendt med knappen ${DateTime.now().millisecondsSinceEpoch}';
    final clicked = <String>[];
    var menus = 0;

    testWidgets('alice clicks it in the web app', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('nb'),
          localizationsDelegates: const [
            ...L10n.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Center(
              // As pages/chat/chat_input_row.dart: a tap sends, a long press
              // or a right click opens «Send med effekt eller som spoiler»
              child: GruppechatSendButton(
                onPressed: () => clicked.add(text),
                onLongPress: () => menus++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // A click in the web app: the tap of the one node the browser gets for
      // the button, the screen reader's «Send»
      final button = find.semantics.byPredicate(
        (n) => !n.isMergedIntoParent && n.getSemanticsData().tooltip == 'Send',
      );
      expect(
        button.evaluate().single.getSemanticsData().hasAction(
          SemanticsAction.tap,
        ),
        isTrue,
      );
      tester.semantics.tap(button);
      await tester.pumpAndSettle();
      expect(menus, 0);
      semantics.dispose();
    });

    // A widget test can't wait for the server, so what the click sent goes
    // out here
    test('and bob gets the message', () async {
      expect(clicked, hasLength(1), reason: 'the click did not reach «Send»');
      // What pages/chat/chat.dart's send() does with the text of the click
      final eventId = await gruppechatSendText(aliceChat, clicked.single);
      final got = await arrives(
        bobTimeline,
        'the message',
        (e) => e.eventId == eventId,
      );
      expect(got.body, text);
    });
  });
}
