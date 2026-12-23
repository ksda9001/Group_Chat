// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'api.dart';
import 'models.dart';
import 'room_crypto.dart';
import 'theme.dart';
import 'ui_errors.dart';

class JoinView extends StatefulWidget {
  const JoinView({
    super.key,
    required this.api,
    this.initialRoomName,
    required this.onJoin,
  });

  final ChatApi api;
  final String? initialRoomName;
  final void Function(MemberSession, String) onJoin;

  @override
  State<JoinView> createState() => _JoinViewState();
}

class _JoinViewState extends State<JoinView> {
  late final _roomName = TextEditingController(text: widget.initialRoomName);
  final _password = TextEditingController();
  final _nickname = TextEditingController();
  ({String roomId, String roomKey, AccessGrant access})? _pending;
  ApiFailure? _error;
  bool _working = false;

  Future<void> _submit() async {
    if (_working) return;
    final pending = _pending;
    if (pending == null && _roomName.text.trim().isEmpty) {
      setState(() => _error = const ApiFailure('enter_room_name'));
      return;
    }
    if (pending == null &&
        (_password.text.isEmpty || _password.text.runes.length > 128)) {
      setState(() => _error = const ApiFailure('enter_room_password'));
      return;
    }
    if (pending != null && _nickname.text.trim().isEmpty) {
      setState(() => _error = const ApiFailure('enter_username'));
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (pending == null) {
        final password = _password.text;
        final room = await widget.api.lookupRoom(_roomName.text);
        final credentials = await RoomEntryCrypto.derive(password, room.salt);
        final access = await widget.api.unlockRoom(
          room.id,
          credentials.credential,
        );
        final roomKey = await credentials.unwrap(access);
        if (!mounted) return;
        _password.clear();
        setState(
          () => _pending = (roomId: room.id, roomKey: roomKey, access: access),
        );
      } else {
        final session = await widget.api.join(
          pending.roomId,
          pending.access.ticket,
          _nickname.text,
        );
        if (!mounted) return;
        _nickname.clear();
        widget.onJoin(session, pending.roomKey);
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        if (error.code == 'access_expired' || error.endsRoom) _pending = null;
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _changeRoom() => setState(() {
    _pending = null;
    _error = null;
  });

  @override
  void dispose() {
    _roomName.dispose();
    _password.dispose();
    _nickname.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 870;
      final top = (constraints.maxHeight * .13).clamp(56.0, 124.0);
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          wide ? 48 : 20,
          wide ? top : 27,
          wide ? 48 : 20,
          36,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 1120 : 520),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const Expanded(
                        child: Entrance(child: _Intro(wide: true)),
                      ),
                      const SizedBox(width: 42),
                      SizedBox(
                        width: 390,
                        child: Entrance(order: 1, child: _joinCard(wide: true)),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Entrance(child: _Intro(wide: false)),
                      const SizedBox(height: 24),
                      Entrance(order: 1, child: _joinCard(wide: false)),
                    ],
                  ),
          ),
        ),
      );
    },
  );

  Widget _joinCard({required bool wide}) {
    final grant = _pending?.access;
    final strings = context.strings;
    return Surface(
      shadow: wide,
      padding: EdgeInsets.all(wide ? 30 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(
                flex: 3,
                child: _Step(
                  strings.passwordStep,
                  active: grant == null,
                  complete: grant != null,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Divider(color: context.colors.line),
                ),
              ),
              Flexible(
                flex: 3,
                child: _Step(strings.usernameStep, active: grant != null),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            grant == null ? strings.verifyRoomPassword : strings.chooseUsername,
            style: const TextStyle(
              fontSize: 25,
              letterSpacing: -.4,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (grant != null) ...[
            const SizedBox(height: 8),
            Text(
              strings.joiningRoom(grant.roomName),
              style: TextStyle(color: context.colors.muted, height: 1.55),
            ),
          ],
          const SizedBox(height: 19),
          if (grant == null) ...[
            FieldLabel(
              strings.roomName,
              child: TextField(
                controller: _roomName,
                enabled: !_working,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.forum_outlined, size: 19),
                ),
              ),
            ),
            const SizedBox(height: 14),
            PasswordInput(
              controller: _password,
              label: strings.roomPassword,
              enabled: !_working,
              onSubmit: _submit,
            ),
          ] else
            FieldLabel(
              strings.username,
              child: TextField(
                key: const ValueKey('nickname'),
                controller: _nickname,
                autofocus: true,
                enabled: !_working,
                maxLength: 24,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
                ),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Notice(_error!.message(strings), error: true),
          ],
          const SizedBox(height: 21),
          FilledButton.icon(
            onPressed: _working ? null : _submit,
            icon: _working
                ? const ActionProgress()
                : Icon(
                    grant == null
                        ? Icons.arrow_forward_rounded
                        : Icons.chat_bubble_outline_rounded,
                    size: 20,
                  ),
            label: Text(
              grant == null ? strings.verifyPassword : strings.enterRoom,
            ),
          ),
          if (grant != null)
            TextButton(
              onPressed: _working ? null : _changeRoom,
              child: Text(strings.backToPassword),
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.label, {this.active = false, this.complete = false});

  final String label;
  final bool active;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final color = complete || active
        ? context.colors.accent
        : context.colors.muted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          complete ? Icons.check_rounded : Icons.circle,
          size: complete ? 15 : 7,
          color: color,
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final title = TextStyle(
      fontSize: wide ? 62 : 34,
      height: 1.12,
      fontWeight: FontWeight.w700,
      letterSpacing: wide ? -2.4 : -.8,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: wide
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 15,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(strings.joinHeadlineLead, style: title),
                        const _HeroPhoto(width: 172, height: 60),
                      ],
                    ),
                    Text(strings.joinHeadlineEnd, style: title),
                  ],
                )
              : Text(strings.joinHeadline, style: title),
        ),
        if (!wide) ...[
          const SizedBox(height: 12),
          const _HeroPhoto(width: 208, height: 58),
        ],
        SizedBox(height: wide ? 21 : 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 310),
          child: Text(
            strings.joinInstructions,
            style: TextStyle(
              color: context.colors.muted,
              fontSize: 15,
              height: 1.6,
            ),
          ),
        ),
        SizedBox(height: wide ? 32 : 14),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.person_outline_rounded,
              size: 18,
              color: context.colors.accent,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                strings.noRegistration,
                style: TextStyle(color: context.colors.muted, fontSize: 14),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HeroPhoto extends StatelessWidget {
  const _HeroPhoto({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(9),
    child: Image.asset(
      'assets/images/sea-glass-envelope.webp',
      width: width,
      height: height,
      fit: BoxFit.cover,
      alignment: const Alignment(.04, .12),
      excludeFromSemantics: true,
    ),
  );
}
