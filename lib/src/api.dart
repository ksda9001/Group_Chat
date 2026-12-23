import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

Uri? serverBase() {
  if (kIsWeb) return Uri.parse(Uri.base.origin);
  return httpsServer(const String.fromEnvironment('CHAT_BASE_URL'));
}

Uri? httpsServer(String address) {
  final uri = Uri.tryParse(address.trim());
  if (uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      (uri.path.isEmpty || uri.path == '/')) {
    return Uri.parse(uri.origin);
  }
  return null;
}

class ApiFailure implements Exception {
  const ApiFailure(this.code);

  final String code;

  String get text => switch (code) {
    'wrong_room_password' => '聊天室密码不正确。',
    'wrong_admin_password' => '管理员密码不正确。',
    'invalid_room_password' => '请输入有效的聊天室密码，创建时需至少 10 个字符。',
    'invalid_room_name' => '请输入 1 至 60 个字符的房间名称。',
    'room_name_taken' => '已有同名聊天室，请换一个名称。',
    'room_key_unavailable' => '无法读取房间的加密密钥，请联系房间管理员。',
    'invalid_nickname' => '请输入 1 至 24 个字符的有效用户名。',
    'nickname_taken' => '这个用户名正在使用，请换一个。',
    'room_closed' => '这个聊天室已关闭。',
    'room_deleted' || 'room_not_found' => '这个聊天室已不存在。',
    'rate_limited' => '操作太频繁，请稍后再试。',
    'server_not_configured' => '服务器还未完成配置。',
    'session_expired' => '会话已过期，请重新进入。',
    'access_expired' => '验证已过期，请重新输入密码。',
    'socket_replaced' => '连接已更新，正在重连。',
    'message_too_long' => '消息过长，请缩短后重试。',
    'network' => '网络连接失败，请稍后重试。',
    _ => '暂时无法完成操作，请稍后重试。',
  };

  bool get endsRoom => const {
    'room_closed',
    'room_deleted',
    'room_not_found',
    'session_expired',
  }.contains(code);

  @override
  String toString() => text;
}

class ChatApi {
  ChatApi(this.base);

  final Uri base;
  final _client = http.Client();

  void close() => _client.close();

  Future<Json> _request(
    String method,
    String path, {
    Json? body,
    String? token,
  }) async {
    final request = http.Request(method, base.replace(path: '/api$path'));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    if (token != null) request.headers['Authorization'] = 'Bearer $token';

    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiFailure(data['error'] as String? ?? 'server_error');
      }
      return data;
    } on TimeoutException {
      throw const ApiFailure('network');
    } on http.ClientException {
      throw const ApiFailure('network');
    } on FormatException {
      throw const ApiFailure('server_error');
    }
  }

  Future<RoomLookup> lookupRoom(String name) async {
    final data = await _request('POST', '/rooms/lookup', body: {'name': name});
    return RoomLookup(data['roomId'] as String, data['salt'] as String);
  }

  Future<AccessGrant> unlockRoom(String room, String credential) async {
    final data = await _request(
      'POST',
      '/rooms/$room/unlock',
      body: {'credential': credential},
    );
    return AccessGrant(
      data['ticket'] as String,
      data['roomName'] as String,
      data['keyNonce'] as String,
      data['wrappedKey'] as String,
    );
  }

  Future<MemberSession> join(
    String room,
    String ticket,
    String nickname,
  ) async {
    final data = await _request(
      'POST',
      '/rooms/$room/join',
      body: {'ticket': ticket, 'nickname': nickname},
    );
    return MemberSession(
      roomId: room,
      token: data['token'] as String,
      memberId: data['memberId'] as String,
      nickname: data['nickname'] as String,
      roomName: data['roomName'] as String,
    );
  }

  Future<void> leave(MemberSession session) => _request(
    'DELETE',
    '/rooms/${session.roomId}/session',
    token: session.token,
  );

  Future<Uri> socket(MemberSession session) async {
    final data = await _request(
      'POST',
      '/rooms/${session.roomId}/socket-ticket',
      token: session.token,
    );
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '/api/rooms/${session.roomId}/socket',
      queryParameters: {'ticket': data['ticket'] as String},
    );
  }

  Future<StoredMessage> post(MemberSession session, Envelope envelope) async {
    final data = await _request(
      'POST',
      '/rooms/${session.roomId}/messages',
      token: session.token,
      body: envelope.toJson(),
    );
    return StoredMessage.fromJson(data['message'] as Json);
  }

  Future<String> adminLogin(String password) async {
    final data = await _request(
      'POST',
      '/admin/login',
      body: {'password': password},
    );
    return data['token'] as String;
  }

  Future<void> adminLogout(String token) =>
      _request('DELETE', '/admin/session', token: token);

  Future<List<Room>> rooms(String token) async {
    final data = await _request('GET', '/admin/rooms', token: token);
    return (data['rooms'] as List).cast<Json>().map(Room.fromJson).toList();
  }

  Future<Room> createRoom(String token, String name, Json entry) async {
    final data = await _request(
      'POST',
      '/admin/rooms',
      token: token,
      body: {'name': name, ...entry},
    );
    return Room.fromJson(data['room'] as Json);
  }

  Future<void> setRoomStatus(String token, String room, bool open) => _request(
    'PATCH',
    '/admin/rooms/$room',
    token: token,
    body: {'status': open ? 'open' : 'closed'},
  );

  Future<void> deleteRoom(String token, String room) =>
      _request('DELETE', '/admin/rooms/$room', token: token);
}
