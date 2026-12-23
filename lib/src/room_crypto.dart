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

class RoomEntryCrypto {
  RoomEntryCrypto._(this.salt, this.credential, this._wrappingKey);

  static final _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  );
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 64);

  final String salt;
  final String credential;
  final SecretKey _wrappingKey;

  static Future<RoomEntryCrypto> derive(String password, String salt) async {
    final masterKey = await _pbkdf2.deriveKeyFromPassword(
      password: password,
      nonce: RoomCrypto._decode(salt),
    );
    final derived = await _hkdf.deriveKey(
      secretKey: masterKey,
      info: utf8.encode('group-chat/room-credentials/v2'),
    );
    final bytes = await derived.extractBytes();
    return RoomEntryCrypto._(
      salt,
      RoomCrypto._encode(bytes.sublist(0, 32)),
      SecretKey(bytes.sublist(32)),
    );
  }

  List<int> get _aad => utf8.encode('group-chat/room-key/v2/$salt');

  Future<Json> wrap(String roomKey) async {
    final wrapped = await RoomCrypto._aes.encrypt(
      RoomCrypto._decode(roomKey),
      secretKey: _wrappingKey,
      aad: _aad,
    );
    return {
      'salt': salt,
      'credential': credential,
      'keyNonce': RoomCrypto._encode(wrapped.nonce),
      'wrappedKey': RoomCrypto._encode([
        ...wrapped.cipherText,
        ...wrapped.mac.bytes,
      ]),
    };
  }

  Future<String> unwrap(AccessGrant grant) async {
    try {
      final encrypted = RoomCrypto._decode(grant.wrappedKey);
      if (encrypted.length != 48) throw const FormatException();
      final key = await RoomCrypto._aes.decrypt(
        SecretBox(
          encrypted.sublist(0, 32),
          nonce: RoomCrypto._decode(grant.keyNonce),
          mac: Mac(encrypted.sublist(32)),
        ),
        secretKey: _wrappingKey,
        aad: _aad,
      );
      return RoomCrypto._encode(key);
    } on SecretBoxAuthenticationError {
      throw const ApiFailure('room_key_unavailable');
    } on FormatException {
      throw const ApiFailure('room_key_unavailable');
    }
  }
}
