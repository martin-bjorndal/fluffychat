// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/gruppechat/sign_up.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';

void main() {
  const token = registrationTokenStage;
  const dummy = 'm.login.dummy';

  group('normalizeUsername', () {
    test('trims and lowercases', () {
      expect(normalizeUsername('  Martin '), 'martin');
    });

    test('accepts a whole Matrix ID', () {
      expect(normalizeUsername('@Martin:chat.example.no'), 'martin');
    });
  });

  group('displayHost', () {
    test('decodes punycode labels', () {
      expect(displayHost('chat.xn--c-5ga.no'), 'chat.cø.no');
      expect(displayHost('xn--bcher-kva.example'), 'bücher.example');
      expect(displayHost('xn--fiq228c.com'), '中文.com');
    });

    test('leaves plain and broken labels alone', () {
      expect(displayHost('matrix.org'), 'matrix.org');
      expect(displayHost('xn--a!b.no'), 'xn--a!b.no');
    });
  });

  group('nextSignUpStage', () {
    test('starts with the invite code', () {
      expect(
        nextSignUpStage([
          [token, dummy],
        ], []),
        token,
      );
    });

    test('then the confirmation step', () {
      expect(
        nextSignUpStage(
          [
            [token, dummy],
          ],
          [token],
        ),
        dummy,
      );
    });

    test('skips flows it cannot finish', () {
      expect(
        nextSignUpStage([
          ['m.login.recaptcha', dummy],
          [token, dummy],
        ], []),
        token,
      );
    });

    test('open servers only need the confirmation step', () {
      expect(
        nextSignUpStage([
          [dummy],
        ], []),
        dummy,
      );
    });

    test('gives up when every flow needs something else', () {
      expect(
        nextSignUpStage([
          ['m.login.email.identity'],
          ['m.login.recaptcha', dummy],
        ], []),
        isNull,
      );
    });
  });

  test('server errors map to the right form field', () {
    expect(signUpProblemFor('M_USER_IN_USE'), SignUpProblem.usernameTaken);
    expect(
      signUpProblemFor('M_INVALID_USERNAME'),
      SignUpProblem.invalidUsername,
    );
    expect(signUpProblemFor('M_EXCLUSIVE'), SignUpProblem.invalidUsername);
    expect(
      signUpProblemFor('M_PASSWORD_TOO_SHORT'),
      SignUpProblem.weakPassword,
    );
    expect(signUpProblemFor('M_WEAK_PASSWORD'), SignUpProblem.weakPassword);
    expect(signUpProblemFor('M_FORBIDDEN'), SignUpProblem.signUpDisabled);
    expect(signUpProblemFor('M_UNKNOWN'), SignUpProblem.other);
  });

  // The form showed raw exceptions such as «ClientException: Failed to
  // fetch» when the phone was offline.
  test('any sign-up error becomes something the form can say', () {
    expect(
      signUpProblemForError(
        const SignUpException(SignUpProblem.invalidInviteCode),
      ),
      SignUpProblem.invalidInviteCode,
    );
    expect(
      signUpProblemForError(
        MatrixException.fromJson({'errcode': 'M_USER_IN_USE'}),
      ),
      SignUpProblem.usernameTaken,
    );
    expect(
      signUpProblemForError(http.ClientException('Failed to fetch')),
      SignUpProblem.noConnection,
    );
    expect(
      signUpProblemForError(TimeoutException('slow')),
      SignUpProblem.noConnection,
    );
    expect(signUpProblemForError(StateError('bug')), SignUpProblem.other);
    expect(signUpServerMessage(StateError('bug')), isNull);
    expect(
      signUpServerMessage(
        const SignUpException(SignUpProblem.other, 'Server says no'),
      ),
      'Server says no',
    );
  });
}
