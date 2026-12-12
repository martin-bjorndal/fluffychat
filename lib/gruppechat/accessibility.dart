// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/matrix_group.dart';
import 'package:fluffychat/gruppechat/spoilers.dart';
import 'package:fluffychat/gruppechat/web_text_focus.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/universal_html.dart' as web;

/// Screen readers, keyboards and large text (WCAG 2.2 AA).

SemanticsHandle? _webSemantics;

/// In a browser, Flutter only builds what screen readers read after a hidden
/// "Enable accessibility" button is pressed, which most screen reader users
/// never find. The web app turns it on from the start.
void gruppechatEnsureSemanticsOnWeb() {
  if (!kIsWeb || _webSemantics != null) return;
  _webSemantics = SemanticsBinding.instance.ensureSemantics();
  // With semantics on, typing can stop after some clicks (s163)
  gruppechatWatchWebTextFocus();
}

/// Gives the web page the app's language (`<html lang>`), so screen readers
/// read Norwegian with a Norwegian voice.
void gruppechatSetDocumentLang(Locale locale) {
  if (!kIsWeb) return;
  final tag = locale.toLanguageTag();
  final root = web.document.documentElement;
  if (root != null && root.getAttribute('lang') != tag) {
    root.setAttribute('lang', tag);
  }
}

/// The text scale of a chat: the app's own font size setting
/// ([factor], `AppSettings.fontSizeFactor`) on top of the phone's or the
/// browser's text size, instead of in place of it.
TextScaler gruppechatChatTextScaler(BuildContext context, double factor) =>
    GruppechatScaledTextScaler(MediaQuery.textScalerOf(context), factor);

/// [base] (the system's text scaling, linear or not) times [factor].
class GruppechatScaledTextScaler extends TextScaler {
  final TextScaler base;
  final double factor;
  const GruppechatScaledTextScaler(this.base, this.factor);

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is GruppechatScaledTextScaler &&
      other.base == base &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}

/// Whether a new message in the open chat is read out by a screen reader:
/// messages from others that arrive while the chat is open, not your own and
/// not older ones loaded from history.
bool gruppechatAnnouncesMessage(Event event, DateTime openedAt) =>
    event.senderId != event.room.client.userID &&
    {EventTypes.Message, EventTypes.Sticker}.contains(event.type) &&
    !event.redacted &&
    !event.originServerTs.isBefore(openedAt);

/// Reads new messages in the open chat out to screen readers, politely (after
/// what is being read now) and at most one every [minGap], so a busy chat
/// doesn't drown everything else out. Messages in between are skipped; they
/// are in the list for whoever wants to go back to them.
class GruppechatMessageAnnouncer {
  final Duration minGap;
  final DateTime Function() _now;
  final Future<void> Function(String text) _announce;
  final _announced = <String>{};
  DateTime? _last;

  GruppechatMessageAnnouncer({
    required Future<void> Function(String text) announce,
    this.minGap = const Duration(seconds: 3),
    DateTime Function()? now,
  }) : _announce = announce,
       _now = now ?? DateTime.now;

  /// The usual announcer for a chat on screen.
  factory GruppechatMessageAnnouncer.forView(BuildContext context) {
    final view = View.of(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    return GruppechatMessageAnnouncer(
      announce: (text) =>
          SemanticsService.sendAnnouncement(view, text, direction),
    );
  }

  /// Announces "[sender]: [body]" for the message [eventId], unless it was
  /// announced already or the last announcement was less than [minGap] ago.
  /// Returns the text announced.
  String? announce({
    required String eventId,
    required String sender,
    required String body,
  }) {
    if (!_announced.add(eventId)) return null;
    final now = _now();
    final last = _last;
    if (last != null && now.difference(last) < minGap) return null;
    _last = now;
    final text = gruppechatAnnouncementText(sender, body);
    _announce(text);
    return text;
  }
}

/// Reads [event], a new message from someone else, out with [announcer]:
/// "Alice: hi", with the group nickname and the text as the chat list shows
/// it.
String? gruppechatAnnounceNewMessage(
  GruppechatMessageAnnouncer announcer,
  Event event,
  L10n l10n,
) {
  final locals = MatrixLocals(l10n);
  return announcer.announce(
    eventId: event.eventId,
    sender: event.senderFromMemoryOrFallback.groupDisplayname(i18n: locals),
    body: event.calcLocalizedBodyFallback(
      locals,
      hideReply: true,
      plaintextBody: true,
    ),
  );
}

/// "Alice: hi", with long messages cut short.
String gruppechatAnnouncementText(String sender, String body, {int max = 200}) {
  var text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length > max) text = '${text.substring(0, max).trimRight()}…';
  return '$sender: $text';
}

/// What a screen reader says for a message: who sent it, when, what it says
/// ([body], when the bubble's own text isn't read separately) and whether
/// it was edited or couldn't be sent.
String gruppechatMessageSemanticsLabel({
  required String sender,
  required String time,
  String? body,
  bool edited = false,
  String? editedText,
  String? status,
}) {
  final parts = <String>[sender, time];
  final text = body?.replaceAll(RegExp(r'\s+'), ' ').trim();
  final label = StringBuffer(parts.where((p) => p.isNotEmpty).join(', '));
  if (text != null && text.isNotEmpty) label.write(': $text');
  if (edited && editedText != null) label.write(', $editedText');
  if (status != null && status.isNotEmpty) label.write(', $status');
  return label.toString();
}

/// Whether a message's text is plain enough that the message label can carry
/// it, with the bubble's own text hidden from screen readers: text without
/// links, which then still need their own nodes.
bool gruppechatTextInLabel(Event event) {
  if (event.type != EventTypes.Message || event.redacted) return false;
  if (!{
    MessageTypes.Text,
    MessageTypes.Notice,
    MessageTypes.Emote,
  }.contains(event.messageType)) {
    return false;
  }
  final formatted = event.formattedText;
  if (formatted.contains('<a ')) return false;
  // A spoiler's label to tap needs its own node, and the text is hidden
  if (gruppechatHasSpoiler(event)) return false;
  return !RegExp(
    r'(https?://|www\.)',
    caseSensitive: false,
  ).hasMatch(event.body);
}

/// The alternative text of a picture or GIF: its caption or a description in
/// its body, otherwise "Picture from Alice". A body that is only a file name
/// (`IMG_1234.jpg`) describes nothing.
String gruppechatImageLabel({
  required L10n l10n,
  required Event event,
  required String sender,
  required bool isGif,
  required bool captionShown,
}) {
  final fallback = isGif
      ? l10n.gruppechatGifFrom(sender)
      : l10n.gruppechatImageFrom(sender);
  if (captionShown) return fallback;
  final body = event.body.trim();
  final fileName = event.content.tryGet<String>('filename');
  final looksLikeFile =
      body.isEmpty ||
      body == fileName ||
      RegExp(r'^[^\s]+\.[A-Za-z0-9]{2,5}$').hasMatch(body);
  if (looksLikeFile) return fallback;
  return '$fallback: $body';
}

/// What a screen reader says for a reaction under a message.
String gruppechatReactionLabel({
  required L10n l10n,
  required String reaction,
  required int count,
  required bool reacted,
}) {
  final name = reaction.startsWith('mxc://') ? l10n.customReaction : reaction;
  return reacted
      ? l10n.gruppechatReactionYouReacted(name, count)
      : l10n.gruppechatReactionCount(name, count);
}

/// Behind the time, name and "(edited)" of messages on a background picture,
/// so they keep their contrast whatever the picture behind them (WCAG 1.4.3).
/// Without [enabled] it is just [child].
class GruppechatWallpaperScrim extends StatelessWidget {
  final bool enabled;
  final Widget child;
  const GruppechatWallpaperScrim({
    required this.enabled,
    required this.child,
    super.key,
  });

  /// How opaque the scrim is: enough that the theme's text colours on it
  /// keep 4.5:1 even over a black or white picture.
  static const alpha = 0xE6;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withAlpha(alpha),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: child,
      ),
    );
  }
}

/// The WCAG contrast ratio of two opaque colours, 1 to 21.
double gruppechatContrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// Takes the keyboard focus when it first shows, as the emoji picker does
/// when it opens in place of the keyboard, so focus isn't lost (WCAG 2.4.3).
class GruppechatFocusOnShow extends StatefulWidget {
  final Widget child;
  const GruppechatFocusOnShow({required this.child, super.key});

  @override
  State<GruppechatFocusOnShow> createState() => _GruppechatFocusOnShowState();
}

class _GruppechatFocusOnShowState extends State<GruppechatFocusOnShow> {
  final _focusNode = FocusNode(debugLabel: 'GruppechatFocusOnShow');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _focusNode, child: widget.child);
}

/// Makes a round picture that can be tapped, like an avatar, reachable and
/// usable with a keyboard (Enter or Space) and named for screen readers,
/// with a visible ring while it has the keyboard focus (WCAG 2.1.1, 2.4.7).
class GruppechatTappableCircle extends StatefulWidget {
  final VoidCallback onTap;
  final String? label;
  final Widget child;
  const GruppechatTappableCircle({
    required this.onTap,
    required this.child,
    this.label,
    super.key,
  });

  @override
  State<GruppechatTappableCircle> createState() =>
      _GruppechatTappableCircleState();
}

class _GruppechatTappableCircleState extends State<GruppechatTappableCircle> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          excludeFromSemantics: true,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: _focused
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 3,
                    )
                  : null,
            ),
            // The label names it; the letters or picture inside add nothing
            child: widget.label == null
                ? widget.child
                : ExcludeSemantics(child: widget.child),
          ),
        ),
      ),
    );
  }
}
