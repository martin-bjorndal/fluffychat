// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// A «+» at the start of a line, as in «+ ta med kake», stays text in a sent
// message instead of becoming a bullet. «-» and «*» still make lists, and all
// other formatting is as before.

import 'package:fluffychat/gruppechat/room_tags.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:matrix/matrix.dart';
// The SDK's own markdown, as Room.sendTextEvent uses it
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart';

/// A «+» that markdown would read as a list marker: after at most three
/// spaces and any «>» of a quote, followed by a space, a tab or nothing.
final _plusMarker = RegExp(r'^((?: {0,3}>[ \t]?)* {0,3})\+(?=[ \t]|$)');

/// A line opening fenced code, as markdown reads it.
final _fenceStart = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');

/// A line opening and one ending a $$ block, as the SDK's BlockLatexSyntax
/// reads them.
final _mathStart = RegExp(r'^ {0,3}\$\$');
final _mathEnd = RegExp(r'^(.*)\$\$\s*$');

/// [text] with every «+» that would start a bulleted list escaped as `\+`,
/// which markdown shows as a plain «+». Lines inside fenced code (``` or
/// ~~~, an unclosed fence running to the end) and, when [latex] is on as in
/// the SDK, $$ blocks are kept as they are, since a backslash would show
/// there.
String gruppechatKeepPlusAsText(String text, {bool latex = true}) {
  RegExp? fenceEnd;
  var inMath = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (fenceEnd != null) {
      if (fenceEnd.hasMatch(line)) fenceEnd = null;
      continue;
    }
    if (inMath) {
      if (_mathEnd.hasMatch(line)) inMath = false;
      continue;
    }
    final fence = _fenceStart.firstMatch(line);
    // A ``` with another ` after it on the line is inline code, not a fence
    if (fence != null &&
        !(fence[1]!.startsWith('`') && fence[2]!.contains('`'))) {
      final marks = fence[1]!;
      fenceEnd = RegExp(
        '^ {0,3}${RegExp.escape(marks[0])}{${marks.length},}[ \\t]*\$',
      );
      continue;
    }
    if (latex && _mathStart.hasMatch(line)) {
      // $$x$$ on one line is a whole block
      final end = _mathEnd.firstMatch(line);
      inMath = end == null || end[1]!.trim().isEmpty;
      continue;
    }
    lines[i] = line.replaceFirstMapped(_plusMarker, (m) => '${m[1]}\\+');
  }
  return lines.join('\n');
}

/// The formatted_body for [text] in [room], or null when it would show the
/// same as the plain text: the SDK's markdown, as Room.sendTextEvent makes
/// it, with a «+» at the start of a line kept as text.
String? gruppechatFormattedBody(Room room, String text) {
  final latex = room.client.enableLatexMarkdown;
  final html = markdown(
    gruppechatKeepPlusAsText(text, latex: latex),
    getEmotePacks: () => room.getImagePacksFlat(ImagePackUsage.emoticon),
    // A member, or another group chat tagged as @[Name] (room_tags.dart)
    getMention: gruppechatGetMention(room),
    convertLinebreaks: room.client.convertLinebreaksInFormatting,
    enableLatex: latex,
  );
  // As the SDK checks it: plain text comes back with only line breaks and
  // the characters markdown escapes
  final shown = html
      .replaceAll(RegExp(r'<br />\n?'), '\n')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  return shown == text ? null : html;
}

/// Sends [text] to [room] as Room.sendTextEvent does, but with a «+» at the
/// start of a line kept as text ([gruppechatKeepPlusAsText]). A command
/// (when [parseCommands] and [text] starts with «/») goes to the SDK as
/// before, as does text without such a «+» or a tagged group chat
/// (lib/gruppechat/room_tags.dart). Text that is one `||…||`, or
/// all of it when [sendAsSpoiler], is hidden whole until it is tapped open
/// (lib/gruppechat/spoilers.dart).
Future<String?> gruppechatSendText(
  Room room,
  String text, {
  Event? inReplyTo,
  String? editEventId,
  bool parseCommands = true,
  String? threadRootEventId,
  String? threadLastEventId,
  bool displayPendingEvent = true,
  bool sendAsSpoiler = false,
}) {
  final spoiler = gruppechatSpoilerParts(text, sendAsSpoiler: sendAsSpoiler);
  final inner = spoiler?.text ?? text;
  final isCommand = spoiler == null && parseCommands && text.startsWith('/');
  if (isCommand ||
      (spoiler == null &&
          !gruppechatHasRoomTag(room, text) &&
          gruppechatKeepPlusAsText(
                text,
                latex: room.client.enableLatexMarkdown,
              ) ==
              text)) {
    return room.sendTextEvent(
      text,
      inReplyTo: inReplyTo,
      editEventId: editEventId,
      parseCommands: parseCommands,
      threadRootEventId: threadRootEventId,
      threadLastEventId: threadLastEventId,
      displayPendingEvent: displayPendingEvent,
    );
  }
  final content = <String, Object?>{
    'msgtype': MessageTypes.Text,
    // What editing starts from
    'body': spoiler != null && sendAsSpoiler && !text.trim().startsWith('||')
        ? gruppechatWrapSpoiler(inner)
        : text,
  };
  // Mentions found as Room.sendTextEvent finds them, in a spoiler too
  final mentions = inner
      .split('@')
      .skip(1)
      .map(
        (part) => part.startsWith('[')
            ? '@${part.split(']').first}]'
            : '@${part.split(RegExp(r'\s+')).first}',
      )
      .toList();
  final mentionsRoom = mentions.remove('@room');
  final userIds = {
    for (final mention in mentions)
      ?(mention.isValidMatrixIdStrict() ? mention : room.getMention(mention)),
  }..remove(room.client.userID);
  // As in the SDK, the person replied to, even when that is you
  if (inReplyTo != null) userIds.add(inReplyTo.senderId);
  if (mentionsRoom || userIds.isNotEmpty) {
    content['m.mentions'] = {
      if (mentionsRoom) 'room': true,
      if (userIds.isNotEmpty) 'user_ids': userIds.toList(),
    };
  }
  final formatted = gruppechatFormattedBody(room, inner);
  final html = spoiler == null
      ? formatted
      : gruppechatSpoilerHtml(formatted, inner, reason: spoiler.reason);
  if (html != null) {
    content['format'] = 'org.matrix.custom.html';
    content['formatted_body'] = html;
  }
  return room.sendEvent(
    content,
    inReplyTo: inReplyTo,
    editEventId: editEventId,
    threadRootEventId: threadRootEventId,
    threadLastEventId: threadLastEventId,
    displayPendingEvent: displayPendingEvent,
  );
}
