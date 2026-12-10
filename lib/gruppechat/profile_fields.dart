// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Custom fields in people's Matrix profiles, which Synapse serves without
// any setting: the avatar ring (avatar_ring.dart) and the title after your
// name (user_titles.dart). They don't come through sync, so others look
// them up and keep the answer in memory for a while.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// Whether [e] is no answer about a field at all, like any error that isn't
/// the server's: asked too often.
bool profileFieldNoAnswer(Object e) =>
    e is! MatrixException || e.error == MatrixError.M_LIMIT_EXCEEDED;

/// Sets your own profile [field] to [value].
Future<void> setOwnProfileField(Client client, String field, Object value) =>
    client.setProfileField(client.userID!, field, {field: value});

/// Deletes your own profile [field]; not there is fine.
Future<void> deleteOwnProfileField(Client client, String field) async {
  try {
    await client.deleteProfileField(client.userID!, field);
  } on MatrixException catch (e) {
    if (e.error != MatrixError.M_NOT_FOUND) rethrow;
  }
}

/// Looked-up values of type [T] from people's profiles, per client and user,
/// kept for [maxAge], or [retryAfter] when a lookup got no answer (no
/// network, say). [changes] is bumped when a value looked up anew differs
/// from what was known, so widgets on screen can redraw.
class ProfileFieldCache<T> {
  /// Looks up [userId]'s value: it and whether the lookup got no answer.
  final Future<(T?, bool)> Function(Client client, String userId) lookUp;
  final Duration maxAge;
  final Duration retryAfter;
  final changes = ValueNotifier<int>(0);

  final _lookups = Expando<Map<String, _Lookup<T>>>();

  ProfileFieldCache({
    required this.lookUp,
    this.maxAge = const Duration(hours: 1),
    this.retryAfter = const Duration(seconds: 30),
  });

  /// [userId]'s value as last looked up, or null.
  T? known(Client client, String userId) => _lookups[client]?[userId]?.known;

  /// [userId]'s value, or null for none (or when it can't be looked up).
  /// Asks the server once per [maxAge]; [fresh] asks again at once.
  Future<T?> get(Client client, String userId, {bool fresh = false}) {
    final lookups = _lookups[client] ??= {};
    final before = lookups[userId];
    if (!fresh && before != null && !before.stale(this)) return before.value;
    final completer = Completer<T?>();
    final lookup = lookups[userId] = _Lookup<T>(
      completer.future,
      before?.known,
    );
    lookUp(client, userId).then((result) {
      final (value, failed) = result;
      final earlier = lookup.known;
      lookup.failed = failed;
      // Without an answer, keep showing what was known
      if (!failed) lookup.known = value;
      completer.complete(lookup.known);
      if (before != null && lookup.known != earlier) changes.value++;
    });
    return lookup.value;
  }
}

class _Lookup<T> {
  final DateTime at = DateTime.now();
  final Future<T?> value;

  /// The value once looked up, or until then what was known before.
  T? known;
  bool failed = false;
  _Lookup(this.value, this.known);

  bool stale(ProfileFieldCache<T> cache) =>
      DateTime.now().difference(at) >
      (failed ? cache.retryAfter : cache.maxAge);
}
