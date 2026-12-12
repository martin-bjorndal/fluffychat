// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The message field in the web app (lib/gruppechat/web_text_focus.dart):
// alice writes to bob, opens a spoiler in the chat, and writes on.
//
// Bug (1.1.61): in Chrome on a PC the field sometimes took no typing. The
// web app has semantics on, so a click on a spoiler reaches the app only as
// a semantics tap, while the browser moves its focus off the field's own
// text box. The field kept the app's focus and cursor, but the browser no
// longer passed typing on. Here the browser's part comes through the calls
// its focus and key events make (the browser hook can't run here): the
// field must start over, so alice's second message gets written and sent.
// A real Chrome can't run here.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:fluffychat/gruppechat/web_text_focus.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_server.dart';

void main() {
  group('The message field', skip: skipWithoutTestServer, () {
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

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final first = 'Før spoileren $stamp';
    final second = 'Etter spoileren $stamp';
    // What alice wrote each time she sent
    final written = <String>[];
    var restarts = 0;

    testWidgets('alice writes on after opening a spoiler in the web app', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final focus = FocusNode();
      addTearDown(focus.dispose);
      focus.addListener(() {
        if (!focus.hasFocus) restarts++;
      });
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('nb'),
          localizationsDelegates: const [
            ...L10n.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                // A message in the chat with a spoiler, as bob sends one
                Text.rich(
                  WidgetSpan(
                    child: GruppechatSpoiler(
                      content: () => const [TextSpan(text: 'Hemmeleg')],
                      textColor: Colors.black,
                      fontSize: 16,
                    ),
                  ),
                ),
                // The message field, as in pages/chat/input_bar.dart
                TextField(
                  key: const Key('field'),
                  controller: controller,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 8,
                  autofocus: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);

      await tester.enterText(find.byKey(const Key('field')), first);
      written.add(controller.text);
      controller.clear();
      await tester.pump();

      // The click on the spoiler: only its semantics tap reaches the app...
      tester.semantics.tap(
        find.semantics.byPredicate(
          (n) =>
              !n.isMergedIntoParent &&
              n.getSemanticsData().hasAction(SemanticsAction.tap) &&
              n.getSemanticsData().label.contains('Spoiler'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('spoiler_open')), findsOneWidget);
      // ...so the field keeps the app's focus
      expect(focus.hasFocus, isTrue);

      // ...while the browser's focus leaves the field's box
      final node = tester
          .getSemantics(
            find.descendant(
              of: find.byKey(const Key('field')),
              matching: find.byType(EditableText),
            ),
          )
          .id;
      final lost = gruppechatTextFieldLostDomFocus(
        nodeId: node,
        pageHasFocus: true,
      );
      await tester.pump(const Duration(milliseconds: 20));
      await lost;

      // She types on: the field starts over, and the rest of what she
      // types gets in
      final restart = gruppechatTypedOutsideTextField();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await restart;
      expect(restarts, 1, reason: 'the field did not start over');
      expect(focus.hasFocus, isTrue);
      await tester.enterText(find.byKey(const Key('field')), second);
      written.add(controller.text);
      semantics.dispose();
    });

    // A widget test can't wait for the server, so what she wrote goes out
    // here, as pages/chat/chat.dart's send() does
    test('and bob gets both messages', () async {
      expect(written, [first, second]);
      for (final text in written) {
        final eventId = await gruppechatSendText(aliceChat, text);
        final got = await arrives(
          bobTimeline,
          'the message «$text»',
          (e) => e.eventId == eventId,
        );
        expect(got.body, text);
      }
    });
  });
}
