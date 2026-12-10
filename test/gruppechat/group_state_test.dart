// SPDX-FileCopyrightText: 2026 Martin Bjørndal
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/gruppechat/group_state.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeStateReader implements GroupStateReader {
  final Map<String, Map<String, (String, Map<String, Object?>)>> _states = {};

  void set(
    String type,
    String stateKey,
    Map<String, Object?> content, {
    String sender = '@admin:example.org',
  }) => (_states[type] ??= {})[stateKey] = (sender, content);

  @override
  Map<String, Object?>? content(String type, [String stateKey = '']) =>
      _states[type]?[stateKey]?.$2;

  @override
  String? sender(String type, [String stateKey = '']) =>
      _states[type]?[stateKey]?.$1;

  @override
  Iterable<String> stateKeys(String type) =>
      _states[type]?.keys ?? const <String>[];
}

void main() {
  const alice = '@alice:example.org';
  const bob = '@bob:example.org';

  group('state keys', () {
    test('user keys never start with @', () {
      expect(userStateKey(alice), 'user:@alice:example.org');
      expect(userStateKey(alice).startsWith('@'), isFalse);
    });

    test('round trip', () {
      expect(userIdFromStateKey(userStateKey(bob)), bob);
      expect(userIdFromStateKey(bob), isNull);
      expect(userIdFromStateKey(''), isNull);
    });
  });

  group('colors', () {
    test('parses #RRGGBB as opaque', () {
      expect(parseHexColor('#E91E63'), 0xFFE91E63);
      expect(parseHexColor('e91e63'), 0xFFE91E63);
    });

    test('parses #AARRGGBB', () {
      expect(parseHexColor('#80E91E63'), 0x80E91E63);
    });

    test('rejects invalid values', () {
      expect(parseHexColor('#12345'), isNull);
      expect(parseHexColor('#GGGGGG'), isNull);
      expect(parseHexColor(42), isNull);
      expect(parseHexColor(null), isNull);
    });

    test('formats back', () {
      expect(formatHexColor(0xFFE91E63), '#E91E63');
      expect(formatHexColor(0x80E91E63), '#80E91E63');
      expect(formatHexColor(0xFF000000), '#000000');
    });
  });

  group('roles', () {
    late FakeStateReader reader;
    late GroupState state;

    setUp(() {
      reader = FakeStateReader()
        ..set(GruppechatEventTypes.role, 'gamers', {
          'name': 'Gamers',
          'color': '#00FF00',
        })
        ..set(GruppechatEventTypes.role, 'admins', {'name': 'Admins'})
        ..set(GruppechatEventTypes.role, 'deleted', {})
        ..set(GruppechatEventTypes.role, 'quiet', {
          'name': 'Quiet',
          'mentionable': false,
        })
        ..set(GruppechatEventTypes.memberRoles, userStateKey(alice), {
          'roles': ['admins', 'gamers', 'deleted', 'unknown'],
        })
        ..set(GruppechatEventTypes.memberRoles, userStateKey(bob), {
          'roles': ['gamers'],
        });
      state = GroupState(reader);
    });

    test('lists existing roles sorted by name', () {
      expect(state.roles.map((role) => role.id), ['admins', 'gamers', 'quiet']);
    });

    test('parses role fields', () {
      final gamers = state.roleById('gamers')!;
      expect(gamers.name, 'Gamers');
      expect(gamers.color, 0xFF00FF00);
      expect(gamers.mentionable, isTrue);
      expect(state.roleById('quiet')!.mentionable, isFalse);
      expect(state.roleById('deleted'), isNull);
    });

    test('ignores deleted and unknown roles in assignments', () {
      expect(state.roleIdsOf(alice), {'admins', 'gamers'});
      expect(state.roleIdsOf('@nobody:example.org'), isEmpty);
    });

    test('finds members with a role', () {
      expect(state.membersWithRole('gamers'), unorderedEquals([alice, bob]));
      expect(state.membersWithRole('admins'), [alice]);
      expect(state.membersWithRole('deleted'), isEmpty);
    });

    test('role content round trip', () {
      const role = GroupRole(id: 'mods', name: 'Mods', color: 0xFF123456);
      final parsed = GroupRole.fromContent('mods', role.toContent())!;
      expect(parsed.name, 'Mods');
      expect(parsed.color, 0xFF123456);
      expect(parsed.mentionable, isTrue);
    });
  });

  group('role mentions', () {
    const roles = [
      GroupRole(id: 'admins', name: 'Admins'),
      GroupRole(id: 'game-night', name: 'Game night'),
      GroupRole(id: 'quiet', name: 'Quiet', mentionable: false),
    ];

    test('matches the ID and the name, case-insensitively', () {
      expect(mentionedRoleIds('@admins pin this', roles), {'admins'});
      expect(mentionedRoleIds('hey @ADMINS!', roles), {'admins'});
      expect(mentionedRoleIds('@Game night tonight?', roles), {'game-night'});
      expect(mentionedRoleIds('@game-night', roles), {'game-night'});
    });

    test('needs a clean boundary', () {
      expect(mentionedRoleIds('mail me at x@admins.org', roles), isEmpty);
      expect(mentionedRoleIds('@adminsfoo', roles), isEmpty);
      expect(mentionedRoleIds('@admins:example.org', roles), isEmpty);
      expect(mentionedRoleIds('admins', roles), isEmpty);
    });

    test('@alle as a word mentions everyone', () {
      for (final text in [
        '@alle',
        '@Alle!',
        'hei @alle, kom',
        'Møte (@ALLE)',
      ]) {
        expect(mentionsEveryone(text), isTrue, reason: text);
      }
      for (final text in ['@allen', 'e@alle', 'alle', '@alle-gruppa', '']) {
        expect(mentionsEveryone(text), isFalse, reason: text);
      }
    });

    test('ignores roles that are not mentionable', () {
      expect(mentionedRoleIds('@quiet please', roles), isEmpty);
    });

    test('only notifies for your own roles', () {
      expect(mentionsAnyRole('@admins look', roles, {'admins'}), isTrue);
      expect(mentionsAnyRole('@admins look', roles, {'game-night'}), isFalse);
      expect(mentionsAnyRole('@admins look', roles, {}), isFalse);
    });

    group('where they are in the text', () {
      List<String> marked(
        String text, {
        bool everyone = true,
        List<GroupRole> among = roles,
      }) => [
        for (final (start, end) in groupMentionRanges(
          text,
          among,
          everyone: everyone,
        ))
          text.substring(start, end),
      ];

      test('marks role IDs, role names and @alle', () {
        expect(marked('@admins og @Game night, @ALLE!'), [
          '@admins',
          '@Game night',
          '@ALLE',
        ]);
        expect(marked('pizza @game-night?'), ['@game-night']);
      });

      test('the same text that notifies, nothing else', () {
        expect(marked('x@admins.org @adminsfoo @allen admins'), isEmpty);
        expect(marked('@quiet please'), isEmpty);
        expect(marked('@admins:example.org'), isEmpty);
        expect(marked('hei'), isEmpty);
      });

      test('@alle only where it calls everyone', () {
        expect(marked('@alle og @admins', everyone: false), ['@admins']);
      });

      test('the longer of two overlapping mentions wins', () {
        const overlapping = [
          GroupRole(id: 'game', name: 'Game'),
          GroupRole(id: 'game-night', name: 'Game night'),
        ];
        expect(marked('@game night og @game', among: overlapping), [
          '@game night',
          '@game',
        ]);
      });
    });
  });

  group('role IDs', () {
    test('slugifies names', () {
      expect(roleIdFromName('Game Night!', []), 'game-night');
      expect(roleIdFromName('  Admins  ', []), 'admins');
    });

    test('transliterates Norwegian letters', () {
      expect(roleIdFromName('Gæster på Lørdag', []), 'gaester-pa-lordag');
    });

    test('falls back and stays unique', () {
      expect(roleIdFromName('!!!', []), 'role');
      expect(roleIdFromName('Admins', ['admins']), 'admins-2');
      expect(roleIdFromName('Admins', ['admins', 'admins-2']), 'admins-3');
    });
  });

  group('nicknames', () {
    test('anyone can name anyone', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.nickname, userStateKey(bob), {
          'name': ' Captain ',
          'emoji': '🧭',
        }, sender: alice);
      final nickname = GroupState(reader).nicknameOf(bob)!;
      expect(nickname.name, 'Captain');
      expect(nickname.displayName, 'Captain 🧭');
      expect(nickname.setBy, alice);
    });

    test('empty content clears the nickname', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.nickname, userStateKey(bob), {});
      expect(GroupState(reader).nicknameOf(bob), isNull);
    });

    test('a lock hides nicknames set by others', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.nickname, userStateKey(bob), {
          'name': 'Captain',
        }, sender: alice)
        ..set(GruppechatEventTypes.nicknameLock, bob, {
          'locked': true,
        }, sender: bob);
      final state = GroupState(reader);
      expect(state.isNicknameLocked(bob), isTrue);
      expect(state.nicknameOf(bob), isNull);
    });

    test('a lock keeps the nickname you set yourself', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.nickname, userStateKey(bob), {
          'name': 'Bobby',
        }, sender: bob)
        ..set(GruppechatEventTypes.nicknameLock, bob, {
          'locked': true,
        }, sender: bob);
      expect(GroupState(reader).nicknameOf(bob)!.name, 'Bobby');
    });

    test('content helper trims and drops empty emoji', () {
      expect(GroupNickname.contentFor(' Captain ', emoji: ' '), {
        'name': 'Captain',
      });
    });
  });

  group('pictures in the group', () {
    const picture = 'mxc://example.org/picture';

    test('anyone can give anyone a picture', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.avatar, userStateKey(bob), {
          'url': picture,
        }, sender: alice);
      expect(GroupState(reader).avatarOf(bob), Uri.parse(picture));
      expect(GroupState(reader).avatarOf(alice), isNull);
    });

    test('empty content or a URL that is not mxc gives none', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.avatar, userStateKey(bob), {})
        ..set(GruppechatEventTypes.avatar, userStateKey(alice), {
          'url': 'https://example.org/picture.png',
        });
      expect(GroupState(reader).avatarOf(bob), isNull);
      expect(GroupState(reader).avatarOf(alice), isNull);
    });

    test('the nickname lock keeps only a picture you set yourself', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.avatar, userStateKey(bob), {
          'url': picture,
        }, sender: alice)
        ..set(GruppechatEventTypes.nicknameLock, bob, {
          'locked': true,
        }, sender: bob);
      expect(GroupState(reader).avatarOf(bob), isNull);
      reader.set(GruppechatEventTypes.avatar, userStateKey(bob), {
        'url': picture,
      }, sender: bob);
      expect(GroupState(reader).avatarOf(bob), Uri.parse(picture));
    });

    test('a picture in one chat is kept apart from the group picture', () {
      const chat = '!spill:example.org';
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.avatar, chatAvatarStateKey(chat, bob), {
          'url': picture,
        }, sender: alice)
        ..set(GruppechatEventTypes.avatar, chatAvatarStateKey(chat, alice), {
          'url': 'https://example.org/picture.png',
        });
      final state = GroupState(reader);
      expect(state.chatAvatarOf(chat, bob), Uri.parse(picture));
      expect(state.avatarOf(bob), isNull);
      expect(state.chatAvatarOf('!other:example.org', bob), isNull);
      expect(state.chatAvatarOf(chat, alice), isNull, reason: 'not mxc');
      reader.set(GruppechatEventTypes.nicknameLock, bob, {
        'locked': true,
      }, sender: bob);
      expect(state.chatAvatarOf(chat, bob), isNull, reason: 'locked');
    });

    test('everyone may set them once the group is set up', () {
      expect(groupEventPowerLevels[GruppechatEventTypes.avatar], 0);
      expect(GruppechatEventTypes.all, contains(GruppechatEventTypes.avatar));
    });
  });

  group('backgrounds', () {
    test('parses a gradient', () {
      final background = GroupBackground.fromContent({
        'kind': 'gradient',
        'colors': ['#FF6B6B', '#556270'],
        'rotation': 135,
        'opacity': 60,
      })!;
      expect(background.kind, GroupBackgroundKind.gradient);
      expect(background.colors, [0xFFFF6B6B, 0xFF556270]);
      expect(background.rotation, 135);
      expect(background.opacity, 0.6);
    });

    test('clamps opacity and blur', () {
      final background = GroupBackground.fromContent({
        'kind': 'solid',
        'colors': ['#000000'],
        'opacity': 300,
        'blur': 500,
      })!;
      expect(background.opacity, 1);
      expect(background.blur, 50);
    });

    test('rejects cleared and invalid content', () {
      expect(GroupBackground.fromContent(null), isNull);
      expect(GroupBackground.fromContent({}), isNull);
      expect(GroupBackground.fromContent({'kind': 'sparkles'}), isNull);
      expect(GroupBackground.fromContent({'kind': 'solid'}), isNull);
      expect(
        GroupBackground.fromContent({
          'kind': 'gradient',
          'colors': ['#000000'],
        }),
        isNull,
      );
      expect(GroupBackground.fromContent({'kind': 'image'}), isNull);
    });

    test('a pattern has its figures and two colours', () {
      final hearts = GroupBackground.fromContent({
        'kind': 'pattern',
        'pattern': 'hearts',
        'colors': ['#FFEBF0', '#F48FB1'],
        'opacity': 60,
      })!;
      expect(hearts.pattern, GroupBackgroundPattern.hearts);
      expect(hearts.colors, [0xFFFFEBF0, 0xFFF48FB1]);
      final parsed = GroupBackground.fromContent(hearts.toContent())!;
      expect(parsed.toContent(), hearts.toContent());
      expect(hearts.toContent()['pattern'], 'hearts');
      for (final invalid in [
        {
          'kind': 'pattern',
          'colors': ['#FFFFFF', '#000000'],
        },
        {
          'kind': 'pattern',
          'pattern': 'unicorns',
          'colors': ['#FFFFFF', '#000000'],
        },
        {
          'kind': 'pattern',
          'pattern': 'dots',
          'colors': ['#FFFFFF'],
        },
      ]) {
        expect(
          GroupBackground.fromContent(invalid),
          isNull,
          reason: '$invalid',
        );
      }
      // A pattern only belongs to the pattern kind
      final solid = GroupBackground.fromContent({
        'kind': 'solid',
        'pattern': 'dots',
        'colors': ['#FFFFFF'],
      })!;
      expect(solid.pattern, isNull);
      expect(
        hearts.copyWith(kind: GroupBackgroundKind.solid).toContent(),
        isNot(contains('pattern')),
      );
    });

    test('switching kind in the picker keeps the chosen colours', () {
      const pink = GroupBackground(
        kind: GroupBackgroundKind.solid,
        colors: [0xFFF8BBD0],
        opacity: 0.6,
      );
      final gradient = pink.withKind(GroupBackgroundKind.gradient);
      expect(gradient.isValid, isTrue);
      expect(gradient.colors.first, 0xFFF8BBD0);
      expect(gradient.rotation, 135);
      final pattern = gradient
          .withKind(GroupBackgroundKind.pattern)
          .withColor(1, 0xFF000000);
      expect(pattern.isValid, isTrue);
      expect(pattern.pattern, GroupBackgroundPattern.dots);
      expect(pattern.colors, [0xFFF8BBD0, 0xFF000000]);
      expect(pattern.opacity, 0.6);
      final solid = pattern.withKind(GroupBackgroundKind.solid);
      expect(solid.colors, [0xFFF8BBD0]);
      expect(solid.toContent(), isNot(contains('pattern')));
    });

    test('content round trip', () {
      final image = GroupBackground(
        kind: GroupBackgroundKind.image,
        url: Uri.parse('mxc://example.org/abc'),
        opacity: 0.5,
        blur: 4,
      );
      final parsed = GroupBackground.fromContent(image.toContent())!;
      expect(parsed.kind, GroupBackgroundKind.image);
      expect(parsed.url.toString(), 'mxc://example.org/abc');
      expect(parsed.opacity, 0.5);
      expect(parsed.blur, 4);
    });

    test('content never contains floats, which Matrix rejects', () {
      final contents = [
        for (final (_, preset) in groupBackgroundPresets) preset.toContent(),
        const GroupBackground(
          kind: GroupBackgroundKind.solid,
          colors: [0xFF000000],
          opacity: 0.33,
          blur: 2.5,
        ).toContent(),
      ];
      for (final content in contents) {
        expect(content.values.whereType<double>(), isEmpty, reason: '$content');
      }
      expect(contents.last['opacity'], 33);
      expect(contents.last['blur'], 3);
    });

    test('every preset is valid and survives a round trip', () {
      for (final (name, preset) in groupBackgroundPresets) {
        expect(preset.isValid, isTrue, reason: name);
        expect(
          GroupBackground.fromContent(preset.toContent())?.colors,
          preset.colors,
          reason: name,
        );
      }
    });

    test('a channel overrides the group and none clears it', () {
      const group = GroupBackground(
        kind: GroupBackgroundKind.solid,
        colors: [0xFF000000],
      );
      const channel = GroupBackground(
        kind: GroupBackgroundKind.solid,
        colors: [0xFFFFFFFF],
      );
      const none = GroupBackground(kind: GroupBackgroundKind.none);
      expect(resolveGroupBackground(group: group), group);
      expect(resolveGroupBackground(channel: channel, group: group), channel);
      expect(resolveGroupBackground(channel: none, group: group), isNull);
      expect(resolveGroupBackground(group: group, enabled: false), isNull);
      expect(resolveGroupBackground(), isNull);
    });

    test('the group background is read from state', () {
      final reader = FakeStateReader()
        ..set(GruppechatEventTypes.background, '', {
          'kind': 'solid',
          'colors': ['#1B1F3B'],
        });
      expect(GroupState(reader).background?.colors, [0xFF1B1F3B]);
    });
  });

  group('power levels', () {
    test('adds missing event types and keeps existing values', () {
      final merged = withGroupPowerLevels({
        'users': {alice: 100},
        'events': {'m.room.name': 50, GruppechatEventTypes.background: 50},
        'state_default': 50,
      });
      final events = merged['events']! as Map<String, Object?>;
      expect(merged['users'], {alice: 100});
      expect(merged['state_default'], 50);
      expect(events['m.room.name'], 50);
      expect(events[GruppechatEventTypes.background], 50);
      expect(events[GruppechatEventTypes.nickname], 0);
      expect(events[GruppechatEventTypes.role], 50);
      expect(hasGroupPowerLevels(merged), isTrue);
    });

    test('detects missing setup', () {
      expect(hasGroupPowerLevels(null), isFalse);
      expect(hasGroupPowerLevels({}), isFalse);
      expect(
        hasGroupPowerLevels({
          'events': {GruppechatEventTypes.role: 50},
        }),
        isFalse,
      );
    });

    test('moderators manage roles, everyone else can style and rename', () {
      expect(groupEventPowerLevels[GruppechatEventTypes.role], 50);
      expect(groupEventPowerLevels[GruppechatEventTypes.memberRoles], 50);
      expect(groupEventPowerLevels[GruppechatEventTypes.nickname], 0);
      expect(groupEventPowerLevels[GruppechatEventTypes.nicknameLock], 0);
      expect(groupEventPowerLevels[GruppechatEventTypes.background], 0);
      expect(groupEventPowerLevels.keys.toSet(), GruppechatEventTypes.all);
    });
  });
}
