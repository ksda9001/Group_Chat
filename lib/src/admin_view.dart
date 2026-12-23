// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'models.dart';
import 'room_crypto.dart';
import 'theme.dart';

class AdminView extends StatefulWidget {
  const AdminView({super.key, required this.api});

  final ChatApi api;

  @override
  State<AdminView> createState() => _AdminViewState();
}

class _AdminViewState extends State<AdminView> {
  final _password = TextEditingController();
  String? _token;
  List<Room> _rooms = [];
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'session_expired') {
          _token = null;
          _rooms = [];
        }
        _error = error.text;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() => _run(() async {
    if (_password.text.isEmpty) {
      setState(() => _error = '请输入管理员密码。');
      return;
    }
    final token = await widget.api.adminLogin(_password.text);
    if (!mounted) return;
    _password.clear();
    setState(() => _token = token);
    await _refreshRooms(token);
  });

  Future<void> _refreshRooms(String token) async {
    final rooms = await widget.api.rooms(token);
    if (mounted) setState(() => _rooms = rooms);
  }

  Future<void> _logout() => _run(() async {
    final token = _token!;
    try {
      await widget.api.adminLogout(token);
    } finally {
      if (mounted) {
        setState(() {
          _token = null;
          _rooms = [];
        });
      }
    }
  });

  Future<void> _createRoom() async {
    final details = await showDialog<({String name, String password})>(
      context: context,
      builder: (_) => const _CreateRoomDialog(),
    );
    if (details == null || !mounted) return;
    Room? created;
    await _run(() async {
      final credentials = await RoomEntryCrypto.derive(
        details.password,
        RoomCrypto.randomString(16),
      );
      final entry = await credentials.wrap(RoomCrypto.randomString(32));
      final room = await widget.api.createRoom(_token!, details.name, entry);
      if (!mounted) return;
      created = room;
      setState(() => _rooms = [room, ..._rooms]);
    });
    if (created != null && mounted) {
      await _showRoomDetails(created!, details.password);
    }
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已复制$label')));
    }
  }

  Future<void> _showRoomDetails(Room room, String password) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('聊天室已就绪'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('把聊天室名称和密码发给访客。'),
          const SizedBox(height: 12),
          SelectableText(
            room.name,
            style: const TextStyle(color: accent, fontSize: 18),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => _copy(room.name, '聊天室名称'),
          child: const Text('复制名称'),
        ),
        TextButton(
          onPressed: () => _copy(password, '聊天室密码'),
          child: const Text('复制密码'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('完成'),
        ),
      ],
    ),
  );

  Future<void> _changeStatus(Room room) async {
    if (room.open &&
        !await _confirm(
          '关闭聊天室？',
          '「${room.name}」的当前用户将退出，重新开放后可再次加入。',
          '关闭房间',
        )) {
      return;
    }
    if (!mounted) return;
    await _run(() async {
      await widget.api.setRoomStatus(_token!, room.id, !room.open);
      if (mounted) {
        setState(
          () => _rooms = _rooms
              .map(
                (item) =>
                    item.id == room.id ? item.withStatus(!room.open) : item,
              )
              .toList(),
        );
      }
    });
  }

  Future<void> _deleteRoom(Room room) async {
    if (!await _confirm(
          '删除聊天室？',
          '「${room.name}」及其保存的聊天记录会被删除。',
          '删除房间',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    await _run(() async {
      await widget.api.deleteRoom(_token!, room.id);
      if (!mounted) return;
      setState(() {
        _rooms = _rooms.where((item) => item.id != room.id).toList();
      });
    });
  }

  Future<bool> _confirm(
    String title,
    String message,
    String button, {
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: danger,
                      foregroundColor: background,
                    )
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final token = _token;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            wide ? 42 : 18,
            wide ? 46 : 24,
            wide ? 42 : 18,
            32,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: token == null
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Entrance(child: _loginCard()),
                      ),
                    )
                  : _dashboard(token, wide: wide),
            ),
          ),
        );
      },
    );
  }

  Widget _loginCard() => Surface(
    shadow: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Mark(Icons.admin_panel_settings_outlined, size: 44),
        ),
        const SizedBox(height: 22),
        const Text(
          '管理员登录',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: -.5,
          ),
        ),
        const SizedBox(height: 8),
        const Text('登录后可创建、关闭或删除聊天室。', style: TextStyle(color: muted)),
        const SizedBox(height: 24),
        PasswordInput(
          controller: _password,
          label: '管理员密码',
          enabled: !_busy,
          onSubmit: _login,
        ),
        if (_error != null) ...[
          const SizedBox(height: 13),
          Notice(_error!, error: true),
        ],
        const SizedBox(height: 19),
        FilledButton.icon(
          onPressed: _busy ? null : _login,
          icon: _busy
              ? const ActionProgress()
              : const Icon(Icons.login_rounded, size: 19),
          label: const Text('登录管理后台'),
        ),
      ],
    ),
  );

  Widget _dashboard(String token, {required bool wide}) {
    final open = _rooms.where((room) => room.open).length;
    final actions = Wrap(
      spacing: 8,
      runSpacing: 9,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : _createRoom,
          icon: const Icon(Icons.add_rounded, size: 19),
          label: const Text('创建聊天室'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(() => _refreshRooms(token)),
          icon: const Icon(Icons.refresh_rounded, size: 17),
          label: const Text('刷新'),
        ),
        TextButton.icon(
          onPressed: _busy ? null : _logout,
          icon: const Icon(Icons.logout_rounded, size: 17),
          label: const Text('退出管理'),
        ),
      ],
    );
    const heading = Text(
      '房间管理',
      style: TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -.75,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(child: heading),
              actions,
            ],
          )
        else ...[
          heading,
          const SizedBox(height: 14),
          actions,
        ],
        const SizedBox(height: 22),
        if (_busy) ...[
          const Align(alignment: Alignment.centerLeft, child: ActionProgress()),
          const SizedBox(height: 8),
        ],
        if (_error != null) ...[
          Notice(_error!, error: true),
          const SizedBox(height: 14),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Text(
                '房间列表',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            _RoomStatus('开放中 $open', open: true),
            _RoomStatus('已关闭 ${_rooms.length - open}', open: false),
          ],
        ),
        const SizedBox(height: 12),
        if (_rooms.isEmpty)
          const Surface(
            child: Row(
              children: [
                Mark(Icons.forum_outlined, size: 47),
                SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '还没有聊天室',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 5),
                      Text(
                        '创建房间后，访客可用名称和密码加入。',
                        style: TextStyle(color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          Surface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, room) in _rooms.indexed) ...[
                  if (index > 0) const Divider(height: 1, color: line),
                  Entrance(
                    key: ValueKey(room.id),
                    order: index.clamp(0, 4),
                    child: _roomRow(room),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _roomRow(Room room) => Padding(
    padding: const EdgeInsets.fromLTRB(17, 13, 16, 13),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final info = Row(
          children: [
            const Mark(Icons.forum_outlined, size: 40),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        room.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      _RoomStatus(room.open ? '开放中' : '已关闭', open: room.open),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${room.messageCount} 条加密消息 · ${_date(room.createdAt)}',
                    style: const TextStyle(
                      color: muted,
                      fontSize: 13,
                      fontFamily: 'Geist Mono',
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final actions = Wrap(
          spacing: 3,
          children: [
            TextButton.icon(
              onPressed: _busy ? null : () => _copy(room.name, '聊天室名称'),
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('复制名称'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : () => _changeStatus(room),
              icon: Icon(
                room.open
                    ? Icons.lock_outline_rounded
                    : Icons.lock_open_rounded,
                size: 17,
              ),
              label: Text(room.open ? '关闭房间' : '重新开放'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : () => _deleteRoom(room),
              style: TextButton.styleFrom(foregroundColor: danger),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: const Text('删除房间'),
            ),
          ],
        );
        return constraints.maxWidth >= 660
            ? Row(
                children: [
                  Expanded(child: info),
                  const SizedBox(width: 10),
                  actions,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [info, const SizedBox(height: 7), actions],
              );
      },
    ),
  );

  String _date(DateTime value) =>
      '${value.year} 年 ${value.month} 月 ${value.day} 日';
}

class _RoomStatus extends StatelessWidget {
  const _RoomStatus(this.label, {required this.open});

  final String label;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final color = open ? accent : muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: open ? selectedSurface : input,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: open ? const Color(0xff384842) : line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 5, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog();

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  String? _error;

  void _submit() {
    if (_name.text.trim().isEmpty ||
        _password.text.trim().isEmpty ||
        _password.text.runes.length < 10 ||
        _password.text.runes.length > 128) {
      setState(() => _error = '请输入房间名称和 10 至 128 个字符的密码。');
      return;
    }
    Navigator.pop(context, (name: _name.text, password: _password.text));
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('创建聊天室'),
    scrollable: true,
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldLabel(
            '房间名称',
            child: TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              textInputAction: TextInputAction.next,
            ),
          ),
          const SizedBox(height: 11),
          PasswordInput(
            controller: _password,
            label: '聊天室密码',
            onSubmit: _submit,
          ),
          TextButton.icon(
            onPressed: () => _password.text = RoomCrypto.randomString(15),
            icon: const Icon(Icons.auto_awesome_rounded, size: 17),
            label: const Text('生成随机密码'),
          ),
          if (_error != null) Notice(_error!, error: true),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('创建房间')),
    ],
  );
}
