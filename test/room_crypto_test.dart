import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:group_chat/src/models.dart';
import 'package:group_chat/src/api.dart';
import 'package:group_chat/src/room_crypto.dart';

void main() {
  const member = MemberSession(
    roomId: '34841312-941d-480a-a89f-a9a9f80ebb2a',
    token: 'test-session',
    memberId: '1a8e6e3c-608e-457c-8fda-286801df7fe1',
    nickname: '小林',
    roomName: '聊天室',
  );

  test('Markdown and emoji round-trip with the room key', () async {
    const text = '## 周五计划 🎉\n\n- **见面**\n- `hello`';
    final key = RoomCrypto.randomString(32);
    final sender = RoomCrypto(key);
    final receiver = RoomCrypto(key);
    final envelope = await sender.encrypt(member, text);
    final next = await sender.encrypt(member, text);
    final stored = StoredMessage(
      sequence: 1,
      memberId: member.memberId,
      nickname: member.nickname,
      sentAt: DateTime.utc(2026),
      envelope: envelope,
    );

    expect(envelope.nonce, isNot(next.nonce));
    expect(envelope.ciphertext, isNot(contains(text)));
    expect(await receiver.decrypt(member.roomId, stored), text);
    await expectLater(
      RoomCrypto(RoomCrypto.randomString(32)).decrypt(member.roomId, stored),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
    await expectLater(
      receiver.decrypt('another-room', stored),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('room password unlocks the shared message key', () async {
    const password = 'test room password';
    final salt = RoomCrypto.randomString(16);
    final roomKey = RoomCrypto.randomString(32);
    final creator = await RoomEntryCrypto.derive(password, salt);
    final envelope = await creator.wrap(roomKey);
    final visitor = await RoomEntryCrypto.derive(password, salt);
    final wrong = await RoomEntryCrypto.derive('a different password', salt);
    final access = AccessGrant(
      'test-ticket',
      member.roomName,
      envelope['keyNonce'] as String,
      envelope['wrappedKey'] as String,
    );

    expect(visitor.credential, creator.credential);
    expect(wrong.credential, isNot(creator.credential));
    expect(envelope.values, isNot(contains(roomKey)));
    expect(envelope.values, isNot(contains(password)));
    expect(await visitor.unwrap(access), roomKey);
    await expectLater(
      wrong.unwrap(access),
      throwsA(
        isA<ApiFailure>().having(
          (error) => error.code,
          'code',
          'room_key_unavailable',
        ),
      ),
    );
  });
}
