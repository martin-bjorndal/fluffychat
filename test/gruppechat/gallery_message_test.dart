// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// From the gallery of a chat's search, a picture opened in the viewer has
// "Show in chat", which closes the viewer and goes to the picture's message.
// Opened from the chat itself (with its timeline), the viewer has no such
// button. test/e2e/media_test.dart checks that the chat can find the message.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/gruppechat/gallery_message.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/models/timeline_chunk.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/test_client.dart';

void main() {
  late Room room;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = await prepareTestClient();
    room = Room(id: '!r:test', client: client);
  });

  Event photo(String id, {String type = MessageTypes.Image}) => Event(
    type: EventTypes.Message,
    content: {'msgtype': type, 'body': '$id.png'},
    eventId: '\$$id',
    senderId: '@alice:test',
    originServerTs: DateTime(2026, 1, 1),
    room: room,
  );

  test('the gallery has pictures and videos, not other messages', () {
    expect(gruppechatIsGalleryEvent(photo('a')), isTrue);
    expect(
      gruppechatIsGalleryEvent(photo('b', type: MessageTypes.Video)),
      isTrue,
    );
    expect(
      gruppechatIsGalleryEvent(photo('c', type: MessageTypes.Text)),
      isFalse,
    );
    expect(
      gruppechatIsGalleryEvent(photo('d', type: MessageTypes.File)),
      isFalse,
    );
  });

  test('the message location is the chat with the event', () {
    final uri = Uri.parse(gruppechatMessageLocation(photo('p1')));
    expect(uri.pathSegments, ['rooms', '!r:test']);
    expect(uri.queryParameters['event'], '\$p1');
  });

  Future<GoRouter> openViewer(
    WidgetTester tester, {
    required Event event,
    Timeline? timeline,
  }) async {
    final router = GoRouter(
      initialLocation: '/rooms/!r:test/search',
      routes: [
        GoRoute(
          path: '/rooms/:roomid',
          builder: (context, state) =>
              Text('chat ${state.uri.queryParameters['event']}'),
          routes: [
            GoRoute(
              path: 'search',
              builder: (context, state) => Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showDialog(
                      context: context,
                      builder: (_) => ImageViewer(
                        event,
                        timeline: timeline,
                        outerContext: context,
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        routerConfig: router,
      ),
    );
    // The translations load before the first real frame
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return router;
  }

  testWidgets('"Show in chat" goes from the gallery to the message', (
    tester,
  ) async {
    await openViewer(tester, event: photo('p1'));
    expect(find.byType(ImageViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Show in chat'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ImageViewer), findsNothing);
    expect(find.text('chat \$p1'), findsOneWidget);
  });

  testWidgets('a picture opened in the chat has no "Show in chat"', (
    tester,
  ) async {
    final event = photo('p2');
    final timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: [event]),
    );
    addTearDown(timeline.cancelSubscriptions);
    await openViewer(tester, event: event, timeline: timeline);
    expect(find.byType(ImageViewer), findsOneWidget);
    expect(find.byTooltip('Show in chat'), findsNothing);
  });
}
