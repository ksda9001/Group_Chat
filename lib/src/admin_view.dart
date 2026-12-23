// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../l10n/strings.dart';
import 'api.dart';
import 'models.dart';
import 'room_crypto.dart';
import 'theme.dart';
import 'ui_errors.dart';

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
  ApiFailure? _error;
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
        _error = error;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() => _run(() async {
    if (_password.text.isEmpty) {
      setState(() => _error = const ApiFailure('enter_admin_password'));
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

  Future<void> _copy(String text, {bool password = false}) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      final strings = context.strings;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            password ? strings.roomPasswordCopied : strings.roomNameCopied,
          ),
        ),
      );
    }
  }

  Future<void> _showRoomDetails(Room room, String password) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(dialog.strings.roomReady),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(dialog.strings.shareRoomDetails),
          const SizedBox(height: 12),
          SelectableText(
            room.name,
            style: TextStyle(color: context.colors.accent, fontSize: 18),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => _copy(room.name),
          child: Text(dialog.strings.copyName),
        ),
        TextButton(
          onPressed: () => _copy(password, password: true),
          child: Text(dialog.strings.copyPassword),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: Text(dialog.strings.done),
        ),
      ],
    ),
  );

  Future<void> _changeStatus(Room room) async {
    final strings = context.strings;
    if (room.open &&
        !await _confirm(
          strings.closeRoomTitle,
          strings.closeRoomDescription(room.name),
          strings.closeRoom,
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
    final strings = context.strings;
    if (!await _confirm(
          strings.deleteRoomTitle,
          strings.deleteRoomDescription(room.name),
          strings.deleteRoom,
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
              child: Text(context.strings.cancel),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: context.colors.error,
                      foregroundColor: context.colors.onError,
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

  Widget _loginCard() {
    final strings = context.strings;
    return Surface(
      shadow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Mark(Icons.admin_panel_settings_outlined, size: 44),
          ),
          const SizedBox(height: 22),
          Text(
            strings.adminSignIn,
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              letterSpacing: -.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            strings.adminSignInHint,
            style: TextStyle(color: context.colors.muted),
          ),
          const SizedBox(height: 24),
          PasswordInput(
            controller: _password,
            label: strings.adminPassword,
            enabled: !_busy,
            onSubmit: _login,
          ),
          if (_error != null) ...[
            const SizedBox(height: 13),
            Notice(_error!.message(strings), error: true),
          ],
          const SizedBox(height: 19),
          FilledButton.icon(
            onPressed: _busy ? null : _login,
            icon: _busy
                ? const ActionProgress()
                : const Icon(Icons.login_rounded, size: 19),
            label: Text(strings.signInAdmin),
          ),
        ],
      ),
    );
  }

  Widget _dashboard(String token, {required bool wide}) {
    final strings = context.strings;
    final open = _rooms.where((room) => room.open).length;
    final actions = Wrap(
      spacing: 8,
      runSpacing: 9,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : _createRoom,
          icon: const Icon(Icons.add_rounded, size: 19),
          label: Text(strings.createRoom),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _run(() => _refreshRooms(token)),
          icon: const Icon(Icons.refresh_rounded, size: 17),
          label: Text(strings.refreshRooms),
        ),
        TextButton.icon(
          onPressed: _busy ? null : _logout,
          icon: const Icon(Icons.logout_rounded, size: 17),
          label: Text(strings.signOutAdmin),
        ),
      ],
    );
    final heading = Text(
      strings.roomManagement,
      style: const TextStyle(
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
              Expanded(child: heading),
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
          Notice(_error!.message(strings), error: true),
          const SizedBox(height: 14),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                strings.roomList,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _RoomStatus(strings.openRoomCount(open), open: true),
            _RoomStatus(
              strings.closedRoomCount(_rooms.length - open),
              open: false,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_rooms.isEmpty)
          Surface(
            child: Row(
              children: [
                const Mark(Icons.forum_outlined, size: 47),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.noRooms,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        strings.noRoomsHint,
                        style: TextStyle(color: context.colors.muted),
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
                  if (index > 0) Divider(height: 1, color: context.colors.line),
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

  Widget _roomRow(Room room) {
    final strings = context.strings;
    return Padding(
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
                        _RoomStatus(
                          room.open
                              ? strings.roomStatusOpen
                              : strings.roomStatusClosed,
                          open: room.open,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      strings.roomMetadata(
                        room.messageCount,
                        DateFormat.yMMMd(strings.localeName)
                            .format(room.createdAt),
                      ),
                      style: TextStyle(
                        color: context.colors.muted,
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
                onPressed: _busy ? null : () => _copy(room.name),
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: Text(strings.copyName),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _changeStatus(room),
                icon: Icon(
                  room.open
                      ? Icons.lock_outline_rounded
                      : Icons.lock_open_rounded,
                  size: 17,
                ),
                label: Text(room.open ? strings.closeRoom : strings.reopenRoom),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _deleteRoom(room),
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.error,
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text(strings.deleteRoom),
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
  }
}

class _RoomStatus extends StatelessWidget {
  const _RoomStatus(this.label, {required this.open});

  final String label;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final color = open ? context.colors.accent : context.colors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: open ? context.colors.selectedSurface : context.colors.input,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: open ? context.colors.selectedBorder : context.colors.line,
        ),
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
  ApiFailure? _error;

  void _submit() {
    if (_name.text.trim().isEmpty ||
        _password.text.trim().isEmpty ||
        _password.text.runes.length < 10 ||
        _password.text.runes.length > 128) {
      setState(() => _error = const ApiFailure('create_room_validation'));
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
  Widget build(BuildContext context) {
    final strings = context.strings;
    return AlertDialog(
      title: Text(strings.createRoom),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldLabel(
              strings.roomName,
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
              label: strings.roomPassword,
              onSubmit: _submit,
            ),
            TextButton.icon(
              onPressed: () => _password.text = RoomCrypto.randomString(15),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: Text(strings.generatePassword),
            ),
            if (_error != null) Notice(_error!.message(strings), error: true),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.strings.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(strings.createRoom)),
      ],
    );
  }
}
