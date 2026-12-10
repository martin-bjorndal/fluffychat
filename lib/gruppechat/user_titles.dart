// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Wish from 1.1.57 (Tor Helge): a title after your name in the chat, like
// "Joakim  Subsea Specialist". The title is a custom field in your Matrix
// profile, like the avatar ring (avatar_ring.dart): nothing is sent to
// rooms, it shows in every chat at once, and older apps ignore it. Others
// read it at most an hour old, as custom fields don't come through sync.

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'profile_fields.dart';

/// The profile field with your title, a string.
const userTitleField = 'no.gruppechat.title';

/// The longest title, in characters as people count them.
const userTitleMaxLength = 30;

/// Looked-up titles, kept an hour (see [ProfileFieldCache]).
final _titles = ProfileFieldCache<String>(lookUp: _lookUp);

/// Bumped when a looked-up title has changed, so names on screen redraw.
ValueNotifier<int> get userTitleChanges => _titles.changes;

// Control and format characters (bidi overrides, zero-width spaces), which
// could turn the name around or hide text; but not the joiners and tags
// emoji and flags are made of.
final _hidden = RegExp(
  r'(?![\u{200C}\u{200D}\u{E0020}-\u{E007F}])[\p{Cc}\p{Cf}]',
  unicode: true,
);

/// [text] as a title: on one line, without hidden characters, spaces at
/// the ends or runs of them, at most [userTitleMaxLength] characters; null
/// when nothing is left.
String? normalizeUserTitle(String text) {
  final oneLine = text
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(_hidden, '')
      // Spaces that were on either side of a hidden character
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (oneLine.isEmpty) return null;
  final characters = oneLine.characters;
  if (characters.length <= userTitleMaxLength) return oneLine;
  final cut = characters.take(userTitleMaxLength).toString().trimRight();
  return cut.isEmpty ? null : cut;
}

/// The title in a profile's [fields], or null when there is none or it
/// isn't text.
String? userTitleFromProfile(Map<String, Object?> fields) {
  final value = fields[userTitleField];
  return value is String ? normalizeUserTitle(value) : null;
}

/// The title of [userId] as last looked up, or null.
String? knownUserTitle(Client client, String userId) =>
    _titles.known(client, userId);

/// The title [userId] has given themselves, or null. Kept in memory, so a
/// chat full of someone's messages asks the server once; [fresh] asks again
/// at once.
Future<String?> userTitle(Client client, String userId, {bool fresh = false}) =>
    _titles.get(client, userId, fresh: fresh);

/// The title, and whether the lookup failed without an answer.
Future<(String?, bool)> _lookUp(Client client, String userId) async {
  try {
    return (
      userTitleFromProfile(
        await client.getProfileField(userId, userTitleField),
      ),
      false,
    );
  } catch (e) {
    // No answer at all, or asked too often: try again soon
    if (profileFieldNoAnswer(e)) {
      Logs().d('Could not look up the title of $userId', e);
      return (null, true);
    }
    // The server answered: M_NOT_FOUND when they have no title; anything
    // else (a server without custom fields, say) counts as none too
    if ((e as MatrixException).error != MatrixError.M_NOT_FOUND) {
      Logs().d('No title for $userId', e);
    }
    return (null, false);
  }
}

/// Gives you the title [text], or takes it away when [text] is null or
/// empty. Your own title is then looked up again, so it shows at once.
Future<void> changeUserTitle(Client client, String? text) async {
  final title = text == null ? null : normalizeUserTitle(text);
  final me = client.userID!;
  if (title == null) {
    await deleteOwnProfileField(client, userTitleField);
  } else {
    await setOwnProfileField(client, userTitleField, title);
  }
  await userTitle(client, me, fresh: true);
}

/// The sender's [name] in [style] above a message, followed by their title
/// in normal weight when they have one. On one line: the name comes first,
/// so a long title is what gets cut. Without [showTitle] (in direct chats,
/// where the name is hidden) the title isn't looked up.
class SenderNameWithTitle extends StatefulWidget {
  final Client client;
  final String userId;
  final String name;
  final TextStyle style;
  final bool showTitle;

  const SenderNameWithTitle({
    required this.client,
    required this.userId,
    required this.name,
    required this.style,
    this.showTitle = true,
    super.key,
  });

  @override
  State<SenderNameWithTitle> createState() => _SenderNameWithTitleState();
}

class _SenderNameWithTitleState extends State<SenderNameWithTitle> {
  String? _title;

  @override
  void initState() {
    super.initState();
    userTitleChanges.addListener(_showKnown);
    _lookUp();
  }

  @override
  void didUpdateWidget(SenderNameWithTitle old) {
    super.didUpdateWidget(old);
    if (old.userId != widget.userId ||
        old.client != widget.client ||
        old.showTitle != widget.showTitle) {
      _title = null;
      _lookUp();
    }
  }

  @override
  void dispose() {
    userTitleChanges.removeListener(_showKnown);
    super.dispose();
  }

  void _showKnown() {
    if (!widget.showTitle) return;
    final title = knownUserTitle(widget.client, widget.userId);
    if (mounted && title != _title) setState(() => _title = title);
  }

  void _lookUp() {
    final client = widget.client;
    final userId = widget.userId;
    if (!widget.showTitle || !userId.isValidMatrixIdStrict()) return;
    // Known already, so a new message shows the title from the first frame
    _title = knownUserTitle(client, userId);
    userTitle(client, userId).then((_) => _showKnown());
  }

  @override
  Widget build(BuildContext context) {
    final title = _title;
    return Text.rich(
      TextSpan(
        text: widget.name,
        children: [
          if (title != null)
            TextSpan(
              text: '  $title',
              style: TextStyle(
                fontWeight: FontWeight.normal,
                color: widget.style.color?.withValues(
                  alpha: widget.style.color!.a * 0.8,
                ),
              ),
            ),
        ],
      ),
      style: widget.style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Asks for your title, with [current] filled in. The answer is a record,
/// so that "remove" ((null,)) differs from cancelling (null).
Future<(String?,)?> _showUserTitleChoiceDialog(
  BuildContext context,
  String? current,
) {
  final controller = TextEditingController(text: current ?? '');
  return showDialog<(String?,)>(
    context: context,
    builder: (context) {
      final l10n = L10n.of(context);
      void save() => Navigator.of(context).pop((controller.text,));
      return AlertDialog(
        title: Text(l10n.gruppechatUserTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.gruppechatUserTitleDescription),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: userTitleMaxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: l10n.gruppechatUserTitleHint,
              ),
              onSubmitted: (_) => save(),
            ),
          ],
        ),
        actions: [
          // Also without a title known: it may not have been looked up
          TextButton(
            onPressed: () => Navigator.of(context).pop((null,)),
            child: Text(l10n.gruppechatUserTitleRemove),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          TextButton(onPressed: save, child: Text(l10n.save)),
        ],
      );
    },
  ).whenComplete(controller.dispose);
}

/// Lets you write a title for after your name, or take it away.
Future<void> showUserTitleDialog(BuildContext context, Client client) async {
  // Fresh, as another of your apps may have changed it
  final current = await userTitle(client, client.userID!, fresh: true);
  if (!context.mounted) return;
  final picked = await _showUserTitleChoiceDialog(context, current);
  if (picked == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    future: () => changeUserTitle(client, picked.$1),
  );
}

/// The button under your name in the settings that opens
/// [showUserTitleDialog]. It shows your title when you have one.
class UserTitleButton extends StatefulWidget {
  const UserTitleButton({super.key});

  @override
  State<UserTitleButton> createState() => _UserTitleButtonState();
}

class _UserTitleButtonState extends State<UserTitleButton> {
  Client? _client;
  String? _title;

  @override
  void initState() {
    super.initState();
    userTitleChanges.addListener(_showKnown);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final client = Matrix.of(context).client;
    final me = client.userID;
    if (client == _client || me == null) return;
    _client = client;
    _title = knownUserTitle(client, me);
    userTitle(client, me).then((_) => _showKnown());
  }

  @override
  void dispose() {
    userTitleChanges.removeListener(_showKnown);
    super.dispose();
  }

  void _showKnown() {
    final me = _client?.userID;
    if (me == null || !mounted) return;
    final title = knownUserTitle(_client!, me);
    if (title != _title) setState(() => _title = title);
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () async {
      final client = _client;
      if (client == null) return;
      await showUserTitleDialog(context, client);
      _showKnown();
    },
    icon: const Icon(Icons.badge_outlined, size: 16),
    label: Text(
      _title ?? L10n.of(context).gruppechatUserTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
