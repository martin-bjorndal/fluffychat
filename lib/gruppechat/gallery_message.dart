// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// What the gallery of a chat's search shows: the pictures and videos people
/// sent (pages/chat_search/chat_search_page.dart).
bool gruppechatIsGalleryEvent(Event event) =>
    const {MessageTypes.Image, MessageTypes.Video}.contains(event.messageType);

/// Where [event] shows in its chat: the chat, scrolled to the message and
/// with it highlighted (the `event` parameter of the chat's route).
String gruppechatMessageLocation(Event event) =>
    '/${Uri(pathSegments: ['rooms', event.room.id], queryParameters: {'event': event.eventId})}';

/// "Show in chat" in the picture viewer when it opens from the gallery: it
/// closes the viewer and goes to the message the picture came in.
class GruppechatShowInChatButton extends StatelessWidget {
  final Event event;
  final ButtonStyle? style;

  const GruppechatShowInChatButton({
    required this.event,
    this.style,
    super.key,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    style: style,
    icon: const Icon(Icons.chat_outlined),
    color: Colors.white,
    tooltip: L10n.of(context).gruppechatShowInChat,
    onPressed: () {
      final router = GoRouter.of(context);
      final location = gruppechatMessageLocation(event);
      Navigator.of(context).pop();
      router.go(location);
    },
  );
}
