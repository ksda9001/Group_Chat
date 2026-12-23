typedef Json = Map<String, dynamic>;

class Invitation {
  const Invitation(this.roomId, this.key);

  final String roomId;
  final String key;

  static final _roomId = RegExp(
    r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
  );
  static final _key = RegExp(r'^[A-Za-z0-9_-]{43}$');

  static Invitation? parse(String text, Uri base) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        uri.scheme != base.scheme ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.origin != base.origin) {
      return null;
    }
    final room = uri.queryParameters['room'];
    final key = uri.fragment.startsWith('key=')
        ? uri.fragment.substring(4)
        : null;
    if (room == null ||
        key == null ||
        !_roomId.hasMatch(room) ||
        !_key.hasMatch(key)) {
      return null;
    }
    return Invitation(room, key);
  }

  Uri url(Uri base) => base.replace(
    path: '/',
    queryParameters: {'room': roomId},
    fragment: 'key=$key',
  );
}

class Room {
  const Room({
    required this.id,
    required this.name,
    required this.open,
    required this.createdAt,
    required this.messageCount,
  });

  factory Room.fromJson(Json data) => Room(
    id: data['id'] as String,
    name: data['name'] as String,
    open: data['status'] == 'open',
    createdAt: DateTime.fromMillisecondsSinceEpoch(data['createdAt'] as int),
    messageCount: data['messageCount'] as int,
  );

  final String id;
  final String name;
  final bool open;
  final DateTime createdAt;
  final int messageCount;

  Room withStatus(bool open) => Room(
    id: id,
    name: name,
    open: open,
    createdAt: createdAt,
    messageCount: messageCount,
  );
}

class AccessGrant {
  const AccessGrant(this.ticket, this.roomName);

  final String ticket;
  final String roomName;
}

class MemberSession {
  const MemberSession({
    required this.roomId,
    required this.token,
    required this.memberId,
    required this.nickname,
    required this.roomName,
  });

  final String roomId;
  final String token;
  final String memberId;
  final String nickname;
  final String roomName;
}

class Envelope {
  const Envelope(this.id, this.nonce, this.ciphertext);

  final String id;
  final String nonce;
  final String ciphertext;

  Json toJson() => {'id': id, 'nonce': nonce, 'ciphertext': ciphertext};
}

class StoredMessage {
  const StoredMessage({
    required this.sequence,
    required this.memberId,
    required this.nickname,
    required this.sentAt,
    required this.envelope,
  });

  factory StoredMessage.fromJson(Json data) => StoredMessage(
    sequence: data['seq'] as int,
    memberId: data['memberId'] as String,
    nickname: data['nickname'] as String,
    sentAt: DateTime.fromMillisecondsSinceEpoch(data['sentAt'] as int),
    envelope: Envelope(
      data['id'] as String,
      data['nonce'] as String,
      data['ciphertext'] as String,
    ),
  );

  final int sequence;
  final String memberId;
  final String nickname;
  final DateTime sentAt;
  final Envelope envelope;
}

class ChatMessage {
  const ChatMessage(this.stored, this.markdown);

  final StoredMessage stored;
  final String? markdown;
}
