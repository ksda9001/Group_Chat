import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'models.dart';
import 'room_crypto.dart';

enum ConnectionPhase { connecting, ready, reconnecting, ended }

class ChatController extends ChangeNotifier {
  // Match the server retention window so reconnects can show every stored message.
  static const _historyLimit = 300;

  ChatController(this._api, this.member, String roomKey)
    : _crypto = RoomCrypto(roomKey);

  final ChatApi _api;
  final MemberSession member;
  final RoomCrypto _crypto;
  final Map<String, ChatMessage> _messages = {};
  ConnectionPhase phase = ConnectionPhase.connecting;
  ApiFailure? endedFailure;
  int online = 0;
  bool syncing = true;

  WebSocketChannel? _channel;
  Timer? _retry;
  Timer? _heartbeat;
  DateTime? _lastPong;
  int _failures = 0;
  int _generation = 0;
  bool _disposed = false;
  Envelope? _pending;
  String? _pendingText;

  List<ChatMessage> get messages =>
      _messages.values.toList()
        ..sort((a, b) => a.stored.sequence.compareTo(b.stored.sequence));

  void start() => unawaited(_connect());

  Future<void> _connect() async {
    if (_disposed || phase == ConnectionPhase.ended) return;
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    try {
      final uri = await _api.socket(member);
      if (!current()) return;
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      await channel.ready.timeout(const Duration(seconds: 8));
      if (!current()) return;

      channel.stream
          .asyncMap((event) async {
            if (!current()) return;
            await _onEvent(event, current);
          })
          .listen(
            (_) {},
            onError: (Object _) {
              if (current()) _disconnected();
            },
            onDone: () {
              if (!current()) return;
              switch (channel.closeCode) {
                case 4001:
                  _end('room_closed');
                case 4002:
                  _end('room_deleted');
                case 4003:
                  _end('session_expired');
                default:
                  _disconnected();
              }
            },
            cancelOnError: true,
          );

      _lastPong = DateTime.now();
      _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
        if (!current()) return;
        if (DateTime.now().difference(_lastPong!) >
            const Duration(seconds: 45)) {
          _disconnected();
          return;
        }
        try {
          channel.sink.add('ping');
        } on StateError {
          _disconnected();
        }
      });
    } on ApiFailure catch (error) {
      if (!current()) return;
      if (error.endsRoom) {
        _end(error.code);
      } else {
        _disconnected();
      }
    } on Object {
      if (current()) _disconnected();
    }
  }

  Future<void> _onEvent(Object? event, bool Function() current) async {
    if (event == 'pong') {
      _lastPong = DateTime.now();
      return;
    }
    final body = jsonDecode(event as String) as Json;
    switch (body['type']) {
      case 'snapshot':
        final incoming = (body['messages'] as List).cast<Json>();
        final decoded = await Future.wait(incoming.map(_decode));
        if (!current()) return;
        for (final message in decoded) {
          _messages[message.stored.envelope.id] = message;
        }
        _trimHistory();
        syncing = false;
        _failures = 0;
        phase = ConnectionPhase.ready;
      case 'message':
        final message = await _decode(body['message'] as Json);
        if (!current()) return;
        _messages[message.stored.envelope.id] = message;
        _trimHistory();
      case 'presence':
        online = body['count'] as int;
      case 'room_closed' || 'room_deleted' || 'session_expired':
        _end(body['type'] as String);
        return;
      case 'socket_replaced':
        _disconnected();
        return;
      default:
        return;
    }
    notifyListeners();
  }

  Future<ChatMessage> _decode(Json data) => _open(StoredMessage.fromJson(data));

  Future<ChatMessage> _open(StoredMessage message) async {
    try {
      return ChatMessage(
        message,
        await _crypto.decrypt(member.roomId, message),
      );
    } on SecretBoxAuthenticationError {
      return ChatMessage(message, null);
    } on FormatException {
      return ChatMessage(message, null);
    }
  }

  void _trimHistory() {
    if (_messages.length <= _historyLimit) return;
    for (final message in messages.take(_messages.length - _historyLimit)) {
      _messages.remove(message.stored.envelope.id);
    }
  }

  void _closeConnection() {
    _generation++;
    _heartbeat?.cancel();
    _retry?.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(
        channel.sink.close().then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  void _disconnected() {
    _closeConnection();
    phase = ConnectionPhase.reconnecting;
    online = 0;
    final delay = min(20, 1 << min(_failures++, 5));
    _retry = Timer(Duration(seconds: delay), start);
    notifyListeners();
  }

  void _end(String code) {
    _closeConnection();
    phase = ConnectionPhase.ended;
    syncing = false;
    online = 0;
    endedFailure = ApiFailure(code);
    notifyListeners();
  }

  Future<void> send(String markdown) async {
    if (phase != ConnectionPhase.ready) throw const ApiFailure('network');
    if (markdown != _pendingText || _pending == null) {
      _pending = await _crypto.encrypt(member, markdown);
      _pendingText = markdown;
    }
    try {
      final stored = await _api.post(member, _pending!);
      _pending = null;
      _pendingText = null;
      if (_disposed) return;
      final decoded = await _open(stored);
      if (_disposed) return;
      _messages[stored.envelope.id] = decoded;
      _trimHistory();
      notifyListeners();
    } on ApiFailure catch (error) {
      if (!_disposed && error.endsRoom) _end(error.code);
      rethrow;
    }
  }

  Future<void> leave() async {
    try {
      await _api.leave(member);
    } on ApiFailure {
      // A disconnected browser will release its socket when the screen closes.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _closeConnection();
    _messages.clear();
    _pending = null;
    _pendingText = null;
    super.dispose();
  }
}
