// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Spoilers: text nobody can read before they tap it open. A whole message
// is sent as one from the long press on the send button, and a part of it
// from the menu on selected text («||tekst||», as markdown has it). A
// spoiler that comes in shows as a «tap to read» label until it is tapped;
// notifications, the chat list and reply quotes show it as █ already, as
// the SDK's plain text of a message does.

import 'dart:convert';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'matrix_group.dart';

/// [text] marked as a spoiler in markdown, as the SDK reads `||…||`.
String gruppechatWrapSpoiler(String text) => '||$text||';

/// A message hidden whole: what the label shows of it and its text.
typedef GruppechatSpoilerParts = ({String? reason, String text});

/// [text] as a message hidden whole, if it is one spoiler from start to end,
/// `||…||` with no other `||` inside, or if [sendAsSpoiler] says so (then
/// all of it is the text, `|` and `||` too). Unlike markdown's `||` alone it
/// hides paragraphs, lists and code blocks too. As the SDK reads
/// `||reason|text||`, plain words before a first `|` on the first line are
/// the reason the label shows.
GruppechatSpoilerParts? gruppechatSpoilerParts(
  String text, {
  bool sendAsSpoiler = false,
}) {
  final trimmed = text.trim();
  final wrapped =
      trimmed.length > 4 &&
      trimmed.startsWith('||') &&
      trimmed.endsWith('||') &&
      !trimmed.substring(2, trimmed.length - 2).contains('||');
  if (!wrapped) {
    return sendAsSpoiler && trimmed.isNotEmpty
        ? (reason: null, text: trimmed)
        : null;
  }
  final inner = trimmed.substring(2, trimmed.length - 2);
  final bar = inner.indexOf('|');
  final reason = bar > 0 ? inner.substring(0, bar) : null;
  if (reason != null &&
      !reason.contains(_notPlainReason) &&
      inner.substring(bar + 1).trim().isNotEmpty) {
    return (reason: reason, text: inner.substring(bar + 1));
  }
  return inner.trim().isEmpty ? null : (reason: null, text: inner);
}

/// What makes the words before a `|` more than a plain reason: a line break
/// or markdown, which the SDK doesn't take as one either.
final _notPlainReason = RegExp(r'[\n*_~`\[<\\]');

/// The formatted_body of a message sent whole as a spoiler: its [html], or
/// [text] when it has no formatting, all inside one spoiler span.
String gruppechatSpoilerHtml(String? html, String text, {String? reason}) {
  final inner =
      html ?? const HtmlEscape().convert(text).replaceAll('\n', '<br/>');
  final attribute = reason == null
      ? ''
      : '="${const HtmlEscape(HtmlEscapeMode.attribute).convert(reason)}"';
  return '<span data-mx-spoiler$attribute>$inner</span>';
}

/// Whether [event]'s own text, not a quote of what it replies to, hides
/// anything as a spoiler.
bool gruppechatHasSpoiler(Event event) {
  final formatted = event.formattedText;
  return formatted.contains('data-mx-spoiler') &&
      formatted
          .replaceAll(gruppechatReplyQuoteHtml, '')
          .contains('data-mx-spoiler');
}

/// A spoiler in a message: while closed only a label saying it is one (with
/// the sender's [reason], if any) and that a tap opens it; the hidden text
/// isn't built at all, so neither selection nor a screen reader gets it.
/// Open, [content] shows on a faint background, and a tap closes it again.
/// Both are nodes of their own with their own tap: merged into the message's
/// node, a screen reader, or a click in the web app (which has semantics on),
/// got the message's tap instead, which selects it.
class GruppechatSpoiler extends StatefulWidget {
  final String? reason;
  final Color textColor;
  final double fontSize;

  /// The hidden text, built once it is opened.
  final List<InlineSpan> Function() content;

  const GruppechatSpoiler({
    required this.content,
    required this.textColor,
    required this.fontSize,
    this.reason,
    super.key,
  });

  @override
  State<GruppechatSpoiler> createState() => _GruppechatSpoilerState();
}

class _GruppechatSpoilerState extends State<GruppechatSpoiler> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final reason = widget.reason?.trim() ?? '';
    final color = widget.textColor;
    void toggle() => setState(() => _open = !_open);
    if (_open) {
      return Semantics(
        container: true,
        button: true,
        hint: l10n.gruppechatSpoilerTapToHide,
        onTap: toggle,
        child: GestureDetector(
          key: const Key('spoiler_open'),
          behavior: HitTestBehavior.opaque,
          // The tap is on the node above, with the hint and the text
          excludeFromSemantics: true,
          onTap: toggle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text.rich(
              TextSpan(children: widget.content()),
              style: TextStyle(fontSize: widget.fontSize, color: color),
            ),
          ),
        ),
      );
    }
    final label = reason.isEmpty
        ? l10n.gruppechatSpoiler
        : l10n.gruppechatSpoilerWithReason(reason);
    return Semantics(
      container: true,
      button: true,
      label: '$label. ${l10n.gruppechatSpoilerTapToRead}',
      excludeSemantics: true,
      onTap: toggle,
      child: Material(
        key: const Key('spoiler_closed'),
        color: color.withAlpha(40),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: color.withAlpha(110)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: toggle,
          child: ConstrainedBox(
            // A finger's worth to hit, however short the label
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '🙈 '),
                    TextSpan(
                      text: label,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: ' · ${l10n.gruppechatSpoilerTapToRead}'),
                  ],
                ),
                style: TextStyle(fontSize: widget.fontSize * 0.9, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
