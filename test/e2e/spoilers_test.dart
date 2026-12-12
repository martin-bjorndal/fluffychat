// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Spoilers (lib/gruppechat/spoilers.dart): alice sends bob messages as
// spoilers, as «Send som spoiler» on a long press of the send button does
// (pages/chat/chat.dart wraps the text in ||…|| and sends it). The whole
// message arrives hidden, lists and code too, and what the app shows of it
// outside the chat (chat list, notifications, reply quotes, edit history)
// has no word of it. An edit keeps it hidden, a spoiler sets off no
// fireworks, and a reply to one still can. How the «tap to read» label
// looks and opens on a phone is checked by test/gruppechat/spoilers_test.dart
// and can only be seen there; here bob opens one with a click as the web app
// gets it, through its own semantics node.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/accessibility.dart';
import 'package:fluffychat/gruppechat/captions.dart';
import 'package:fluffychat/gruppechat/edit_history.dart';
import 'package:fluffychat/gruppechat/effects.dart';
import 'package:fluffychat/gruppechat/plus_lines.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/semantics_tap.dart';
import 'utils/test_server.dart';

/// What the chat list and notifications show for [event].
Future<String> listText(Event event) => event.calcLocalizedBody(
  const MatrixDefaultLocalizations(),
  hideReply: true,
  plaintextBody: true,
);

/// The one spoiler span [event]'s text is, failing when there is anything
/// else beside it.
dom.Element wholeSpoiler(Event event) {
  final nodes = html
      .parseFragment(event.formattedText)
      .nodes
      .where((n) => n is! dom.Text || n.text.trim().isNotEmpty)
      .toList();
  expect(nodes, hasLength(1), reason: event.formattedText);
  final span = nodes.single as dom.Element;
  expect(span.localName, 'span');
  expect(span.attributes.containsKey('data-mx-spoiler'), isTrue);
  return span;
}

void main() {
  group('Spoilers', skip: skipWithoutTestServer, () {
    late Client alice;
    late Client bob;
    late Room aliceChat;
    late Room bobChat;
    late Timeline bobTimeline;
    late Timeline aliceTimeline;
    late Event ending;

    setUpAll(() async {
      // Widget tests block the network; these talk to the test server
      HttpOverrides.global = null;
      alice = await logIn('alice');
      bob = await logIn('bob');
      (aliceChat, bobChat) = await directChat(alice, bob);
      aliceTimeline = await aliceChat.getTimeline();
      bobTimeline = await bobChat.getTimeline();
    });
    tearDownAll(logOutEveryone);

    test('a message sent as a spoiler arrives hidden', () async {
      final eventId = await gruppechatSendText(
        aliceChat,
        gruppechatWrapSpoiler('Snape drep Dumbledore'),
      );
      ending = await arrives(
        bobTimeline,
        'the spoiler',
        (e) => e.eventId == eventId,
      );
      expect(wholeSpoiler(ending).text, 'Snape drep Dumbledore');
      expect(gruppechatHasSpoiler(ending), isTrue);
      // The chat list and a notification show only █
      final shown = await listText(ending);
      expect(shown, isNot(contains('Snape')));
      expect(shown, contains('█'));
      expect(ending.plaintextBody, isNot(contains('Dumbledore')));
      // A screen reader gets the label to tap, not the text in the bubble's
      // label
      expect(gruppechatTextInLabel(ending), isFalse);
    });

    // Bug: in the browser on a PC a click on the label selected the message
    // instead of opening it. The web app has semantics on from the start, so
    // a click goes to the nearest node with a tap, and the label was part of
    // the message's node, whose tap selects the message.
    testWidgets('bob opens it with a click in the web app, not selects it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      final semantics = tester.ensureSemantics();
      var selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('nb'),
          localizationsDelegates: const [
            ...L10n.localizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            // As pages/chat/events/message.dart: one node per message, whose
            // tap selects it
            body: Semantics(
              container: true,
              onTap: () => selected++,
              child: HtmlMessage(
                html: ending.formattedText,
                room: bobChat,
                fontSize: 14,
                linkStyle: const TextStyle(color: Colors.blue),
                onOpen: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final secret = find.textContaining('Dumbledore', findRichText: true);
      expect(secret, findsNothing);

      await tapBySemantics(tester, 'trykk for å lese');
      expect(secret, findsOneWidget);
      expect(
        semanticsNodeSaying('Trykk for å skjule').label,
        contains('Dumbledore'),
      );
      await tapBySemantics(tester, 'Trykk for å skjule');
      expect(secret, findsNothing);
      expect(selected, 0);
      semantics.dispose();
    });

    test('lists, paragraphs and code are hidden whole', () async {
      const text =
          'Slik endar det:\n\n- Ho vinn\n- Han reiser\n\n```\nkoden er 1234\n```';
      final eventId = await gruppechatSendText(
        aliceChat,
        gruppechatWrapSpoiler(text),
      );
      final message = await arrives(
        bobTimeline,
        'the long spoiler',
        (e) => e.eventId == eventId,
      );
      final span = wholeSpoiler(message);
      expect(span.querySelectorAll('li'), hasLength(2));
      expect(span.querySelector('pre')?.text, contains('koden er 1234'));
      final shown = await listText(message);
      for (final word in ['endar', 'vinn', 'reiser', '1234']) {
        expect(shown, isNot(contains(word)), reason: word);
      }
    });

    test('a reason shows on the label, the text stays hidden', () async {
      final eventId = await gruppechatSendText(
        aliceChat,
        '||Filmen|Det var ein draum heile tida||',
      );
      final message = await arrives(
        bobTimeline,
        'the spoiler with a reason',
        (e) => e.eventId == eventId,
      );
      final span = wholeSpoiler(message);
      expect(span.attributes['data-mx-spoiler'], 'Filmen');
      expect(span.text, 'Det var ein draum heile tida');
      final shown = await listText(message);
      expect(shown, contains('Filmen'));
      expect(shown, isNot(contains('draum')));
    });

    test('«Send som spoiler» hides text with | and || in it', () async {
      // As chat.dart sends it from the long press on the send button
      final eventId = await gruppechatSendText(
        aliceChat,
        'Vinnaren er Ola | og || Kari',
        sendAsSpoiler: true,
      );
      final message = await arrives(
        bobTimeline,
        'the spoiler with bars',
        (e) => e.eventId == eventId,
      );
      final span = wholeSpoiler(message);
      expect(span.attributes['data-mx-spoiler'], '');
      expect(span.text, 'Vinnaren er Ola | og || Kari');
      expect(await listText(message), isNot(contains('Ola')));
    });

    test('a spoiler starting with / is no command', () async {
      final eventId = await gruppechatSendText(
        aliceChat,
        gruppechatWrapSpoiler('/shrug det veit eg ikkje'),
      );
      final message = await arrives(
        bobTimeline,
        'the spoiler with a slash',
        (e) => e.eventId == eventId,
      );
      expect(wholeSpoiler(message).text, '/shrug det veit eg ikkje');
    });

    test(
      'an edit of a spoiler stays hidden, also in the edit history',
      () async {
        // As editing starts from the message's text: the ||…|| stays in it
        final original = aliceTimeline.events.firstWhere(
          (e) => e.eventId == ending.eventId,
        );
        final editText = original
            .getDisplayEvent(aliceTimeline)
            .textToEdit(const MatrixDefaultLocalizations())
            .replaceFirst('Dumbledore', 'Dumbledore i bok 6');
        await gruppechatSendText(
          aliceChat,
          editText,
          editEventId: ending.eventId,
        );
        late Event shown;
        await eventually('bob sees the edit', () {
          shown = bobTimeline.events
              .firstWhere((e) => e.eventId == ending.eventId)
              .getDisplayEvent(bobTimeline);
          return shown.body.contains('bok 6');
        });
        expect(wholeSpoiler(shown).text, 'Snape drep Dumbledore i bok 6');
        expect(await listText(shown), isNot(contains('Snape')));
        final versions = gruppechatEditHistory(
          bobTimeline.events.firstWhere((e) => e.eventId == ending.eventId),
          bobTimeline,
          const MatrixDefaultLocalizations(),
        );
        expect(versions, hasLength(2));
        for (final version in versions) {
          expect(version.text, isNot(contains('Snape')));
        }
      },
    );

    test('an edit without the ||…|| shows the text', () async {
      final eventId = await gruppechatSendText(
        aliceChat,
        gruppechatWrapSpoiler('Ikkje så hemmeleg likevel'),
      );
      await arrives(bobTimeline, 'the spoiler', (e) => e.eventId == eventId);
      await gruppechatSendText(
        aliceChat,
        'Ikkje så hemmeleg likevel',
        editEventId: eventId,
      );
      await eventually('bob sees it open', () {
        final shown = bobTimeline.events
            .firstWhere((e) => e.eventId == eventId)
            .getDisplayEvent(bobTimeline);
        return shown.body == 'Ikkje så hemmeleg likevel' &&
            !gruppechatHasSpoiler(shown);
      });
    });

    test('a spoiler sets off no fireworks, a reply to it still can', () async {
      final eventId = await gruppechatSendText(
        aliceChat,
        gruppechatWrapSpoiler('Gratulerer, du vann!'),
      );
      final spoiler = await arrives(
        bobTimeline,
        'the congratulations',
        (e) => e.eventId == eventId,
      );
      expect(gruppechatCongratulatesOf(spoiler), isFalse);
      expect(gruppechatPlayOf(spoiler), isNull);

      final replyId = await gruppechatSendText(
        bobChat,
        'Gratulerer til deg òg!',
        inReplyTo: spoiler,
      );
      final reply = await arrives(
        aliceTimeline,
        'the reply',
        (e) => e.eventId == replyId,
      );
      // The quote of the spoiler doesn't make the reply one
      expect(gruppechatHasSpoiler(reply), isFalse);
      expect(gruppechatCongratulatesOf(reply), isTrue);
      // The quote above the reply shows the spoiler hidden
      final quoted = await reply.getReplyEvent(aliceTimeline);
      expect(
        quoted!.calcLocalizedBodyFallback(
          const MatrixDefaultLocalizations(),
          hideReply: true,
          plaintextBody: true,
        ),
        isNot(contains('vann')),
      );
    });
  });
}
