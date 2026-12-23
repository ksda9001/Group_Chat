import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:group_chat/src/models.dart';
import 'package:group_chat/src/room_crypto.dart';

void main() {
  const member = MemberSession(
    roomId: '34841312-941d-480a-a89f-a9a9f80ebb2a',
    token: 'test-session',
    memberId: '1a8e6e3c-608e-457c-8fda-286801df7fe1',
    nickname: '小林',
    roomName: '聊天室',
  );

  test('Markdown and emoji round-trip with the invitation key', () async {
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

  test('An invite is accepted only for the configured server', () {
    final base = Uri.parse('https://chat.example.com');
    final invite = Invitation(member.roomId, RoomCrypto.randomString(32));
    final link = invite.url(base);

    expect(Invitation.parse('$link', base)?.key, invite.key);
    expect(Invitation.parse('$link', base)?.roomId, member.roomId);
    expect(
      Invitation.parse('$link', Uri.parse('https://other.example.com')),
      isNull,
    );
    expect(
      Invitation.parse(link.replace(fragment: '').toString(), base),
      isNull,
    );
    expect(Invitation.parse('ftp://chat.example.com', base), isNull);
  });
}
