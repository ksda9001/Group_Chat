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
  final Map<String, Invitation> _invitations = {};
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
          _invitations.clear();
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
    Invitation? created;
    await _run(() async {
      final key = RoomCrypto.randomString(32);
      final room = await widget.api.createRoom(
        _token!,
        details.name,
        details.password,
      );
      if (!mounted) return;
      created = Invitation(room.id, key);
      setState(() {
        _invitations[room.id] = created!;
        _rooms = [room, ..._rooms];
      });
    });
    if (created != null && mounted) await _showInvitation(created!);
  }

  Future<void> _showInvitation(Invitation invitation) async {
    final url = invitation.url(widget.api.base).toString();
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('分享聊天室邀请'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('请保存完整链接，并通过可信渠道单独发送房间密码。管理页面刷新后将无法找回链接中的密钥。'),
              const SizedBox(height: 15),
              Surface(
                color: input,
                padding: const EdgeInsets.all(13),
                child: SelectableText(
                  url,
                  style: const TextStyle(color: accent, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('完成'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: url));
              if (dialog.mounted) Navigator.pop(dialog);
              if (mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('已复制完整邀请链接')));
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('复制邀请链接'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeStatus(Room room) async {
    if (room.open &&
        !await _confirm(
          '关闭聊天室？',
          '「${room.name}」的当前用户将退出。重新开放后，可使用原邀请链接和密码加入。',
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
          '「${room.name}」及其保存的聊天记录会被删除，原邀请随即失效。',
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
        _invitations.remove(room.id);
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
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: constraints.maxWidth >= 700 ? 38 : 18,
          vertical: 27,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: token == null ? 480 : 1030),
            child: token == null ? _loginCard() : _dashboard(token),
          ),
        ),
      ),
    );
  }

  Widget _loginCard() => Surface(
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
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800),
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

  Widget _dashboard(String token) {
    final open = _rooms.where((room) => room.open).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 12,
          alignment: WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _createRoom,
              icon: const Icon(Icons.add_rounded, size: 21),
              label: const Text('创建聊天室'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run(() => _refreshRooms(token)),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('刷新'),
            ),
            TextButton.icon(
              onPressed: _busy ? null : _logout,
              icon: const Icon(Icons.logout_rounded, size: 17),
              label: const Text('退出管理'),
            ),
          ],
        ),
        const SizedBox(height: 19),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (_error != null) ...[
          Notice(_error!, error: true),
          const SizedBox(height: 15),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _RoomStatus('开放中 $open', open: true),
            _RoomStatus('已关闭 ${_rooms.length - open}', open: false),
          ],
        ),
        const SizedBox(height: 16),
        if (_rooms.isEmpty)
          const Surface(
            child: SizedBox(
              width: double.infinity,
              child: Column(
                children: [
                  Icon(Icons.forum_outlined, color: accent, size: 30),
                  SizedBox(height: 12),
                  Text(
                    '还没有聊天室',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 7),
                  Text('创建一个房间来生成邀请链接。', style: TextStyle(color: muted)),
                ],
              ),
            ),
          ),
        for (final room in _rooms)
          Padding(
            key: ValueKey(room.id),
            padding: const EdgeInsets.only(bottom: 12),
            child: Surface(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.forum_outlined, size: 23, color: accent),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          room.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _RoomStatus(room.open ? '开放中' : '已关闭', open: room.open),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '已保存 ${room.messageCount} 条加密消息 · ${_date(room.createdAt)} 创建',
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (_invitations.containsKey(room.id))
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _showInvitation(_invitations[room.id]!),
                          icon: const Icon(Icons.link_rounded, size: 18),
                          label: const Text('分享邀请'),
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
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('删除房间'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _date(DateTime value) =>
      '${value.year} 年 ${value.month} 月 ${value.day} 日';
}

class _RoomStatus extends StatelessWidget {
  const _RoomStatus(this.label, {required this.open});

  final String label;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final color = open ? mint : muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12)),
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
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 60,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: '房间名称'),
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
