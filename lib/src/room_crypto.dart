import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'api.dart';
import 'models.dart';

class RoomCrypto {
  RoomCrypto(String encodedKey)
    : _key = SecretKey(base64Url.decode(base64Url.normalize(encodedKey)));

  static final _aes = AesGcm.with256bits();
  static final _random = Random.secure();
  final SecretKey _key;

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  static List<int> _decode(String value) =>
      base64Url.decode(base64Url.normalize(value));

  static String randomString(int bytes) =>
      _encode(List.generate(bytes, (_) => _random.nextInt(256)));

  static List<int> _aad(String roomId, String memberId, String messageId) =>
      utf8.encode('group-chat/v1/$roomId/$memberId/$messageId');

  Future<Envelope> encrypt(MemberSession member, String markdown) async {
    final cleartext = utf8.encode(markdown);
    if (cleartext.length > 12000) throw const ApiFailure('message_too_long');
    final id = randomString(16);
    final box = await _aes.encrypt(
      cleartext,
      secretKey: _key,
      aad: _aad(member.roomId, member.memberId, id),
    );
    return Envelope(
      id,
      _encode(box.nonce),
      _encode([...box.cipherText, ...box.mac.bytes]),
    );
  }

  Future<String> decrypt(String room, StoredMessage message) async {
    final envelope = message.envelope;
    final encrypted = _decode(envelope.ciphertext);
    final tagOffset = encrypted.length - 16;
    final cleartext = await _aes.decrypt(
      SecretBox(
        encrypted.sublist(0, tagOffset),
        nonce: _decode(envelope.nonce),
        mac: Mac(encrypted.sublist(tagOffset)),
      ),
      secretKey: _key,
      aad: _aad(room, message.memberId, envelope.id),
    );
    return utf8.decode(cleartext);
  }
}
