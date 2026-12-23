// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';
import 'theme.dart';

class JoinView extends StatefulWidget {
  const JoinView({
    super.key,
    required this.api,
    required this.initialInvite,
    required this.onJoin,
  });

  final ChatApi api;
  final Invitation? initialInvite;
  final void Function(MemberSession, Invitation) onJoin;

  @override
  State<JoinView> createState() => _JoinViewState();
}

class _JoinViewState extends State<JoinView> {
  late final _link = TextEditingController(
    text: widget.initialInvite?.url(widget.api.base).toString() ?? '',
  );
  final _password = TextEditingController();
  final _nickname = TextEditingController();
  Invitation? _verifiedInvitation;
  AccessGrant? _grant;
  String? _error;
  bool _working = false;

  Future<void> _submit() async {
    if (_working) return;
    final grant = _grant;
    final invitation =
        _verifiedInvitation ?? Invitation.parse(_link.text, widget.api.base);
    if (invitation == null) {
      setState(() => _error = '请输入本站生成的完整邀请链接。');
      return;
    }
    if (grant == null && _password.text.isEmpty) {
      setState(() => _error = '请输入聊天室密码。');
      return;
    }
    if (grant != null && _nickname.text.trim().isEmpty) {
      setState(() => _error = '请输入你的用户名。');
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      if (grant == null) {
        final access = await widget.api.access(
          invitation.roomId,
          _password.text,
        );
        if (!mounted) return;
        _password.clear();
        setState(() {
          _grant = access;
          _verifiedInvitation = invitation;
        });
      } else {
        final session = await widget.api.join(
          invitation.roomId,
          grant.ticket,
          _nickname.text,
        );
        if (!mounted) return;
        _nickname.clear();
        widget.onJoin(session, invitation);
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.text;
        if (error.code == 'access_expired' || error.endsRoom) {
          _grant = null;
          _verifiedInvitation = null;
        }
      });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _changeInvitation() => setState(() {
    _grant = null;
    _verifiedInvitation = null;
    _error = null;
  });

  @override
  void dispose() {
    _link.dispose();
    _password.dispose();
    _nickname.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 850;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          wide ? 40 : 18,
          wide ? 42 : 24,
          wide ? 40 : 18,
          32,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(flex: 11, child: _Intro(wide: true)),
                      const SizedBox(width: 28),
                      Expanded(flex: 10, child: _joinCard()),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Intro(wide: false),
                      const SizedBox(height: 20),
                      _joinCard(),
                    ],
                  ),
          ),
        ),
      );
    },
  );

  Widget _joinCard() {
    final grant = _grant;
    final fromLink =
        widget.initialInvite != null &&
        _link.text == widget.initialInvite!.url(widget.api.base).toString();
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _Step('密码验证', active: grant == null, complete: grant != null),
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Divider(color: line),
                ),
              ),
              _Step('设置用户名', active: grant != null),
            ],
          ),
          const SizedBox(height: 29),
          Text(
            grant == null ? '验证房间密码' : '你想用什么名字？',
            style: const TextStyle(
              fontSize: 25,
              letterSpacing: -.4,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 9),
          Text(
            grant == null
                ? (fromLink ? '邀请链接已识别，输入密码后继续。' : '粘贴邀请链接，并输入房间创建者提供的密码。')
                : '你即将加入「${grant.roomName}」。房间内的人会看到这个名字。',
            style: const TextStyle(color: muted, height: 1.55),
          ),
          const SizedBox(height: 23),
          if (grant == null) ...[
            TextField(
              controller: _link,
              enabled: !_working,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: '邀请链接',
                hintText: '粘贴完整链接',
                prefixIcon: Icon(Icons.link_rounded, size: 21),
              ),
            ),
            const SizedBox(height: 14),
            PasswordInput(
              controller: _password,
              label: '聊天室密码',
              enabled: !_working,
              onSubmit: _submit,
            ),
          ] else
            TextField(
              key: const ValueKey('nickname'),
              controller: _nickname,
              autofocus: true,
              enabled: !_working,
              maxLength: 24,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: '用户名',
                hintText: '输入显示在聊天中的名字',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 21),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Notice(_error!, error: true),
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
            label: Text(grant == null ? '验证密码' : '进入聊天室'),
          ),
          if (grant != null)
            TextButton(
              onPressed: _working ? null : _changeInvitation,
              child: const Text('返回密码验证'),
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
    final color = complete
        ? mint
        : active
        ? accent
        : muted;
    return Row(
      children: [
        Icon(
          complete
              ? Icons.check_circle_outline_rounded
              : active
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w600,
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
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff291b3d), Color(0xff1a1329), Color(0xff201432)],
      ),
      borderRadius: BorderRadius.circular(23),
      border: Border.all(color: const Color(0xff403052)),
    ),
    child: Stack(
      children: [
        Positioned(
          right: wide ? -65 : -104,
          bottom: wide ? -84 : -116,
          child: const _LockArtwork(),
        ),
        Padding(
          padding: EdgeInsets.all(wide ? 34 : 23),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Mark(Icons.lock_outline_rounded, size: 43),
              SizedBox(height: wide ? 29 : 16),
              Text(
                wide ? '加入加密\n聊天室' : '加入加密聊天室',
                style: TextStyle(
                  fontSize: wide ? 51 : 30,
                  height: 1.13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: wide ? -2.2 : -1,
                ),
              ),
              const SizedBox(height: 13),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: const Text(
                  '凭邀请链接和密码进入。选择一个用户名，即可开始对话。',
                  style: TextStyle(color: muted, height: 1.6),
                ),
              ),
              SizedBox(height: wide ? 36 : 20),
              const Wrap(
                spacing: 17,
                runSpacing: 9,
                children: [
                  _Feature(Icons.verified_user_outlined, '端到端加密'),
                  _Feature(Icons.person_outline_rounded, '无需注册'),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: mint),
      const SizedBox(width: 6),
      Text(text, style: const TextStyle(color: ink, fontSize: 12)),
    ],
  );
}

class _LockArtwork extends StatelessWidget {
  const _LockArtwork();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: SizedBox.square(
        dimension: 290,
        child: Stack(
          alignment: Alignment.center,
          children: [
            for (final size in [286.0, 232.0, 176.0])
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: accent.withValues(alpha: .12)),
                ),
              ),
            Transform.rotate(
              angle: -.24,
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .06),
                  border: Border.all(color: accent.withValues(alpha: .22)),
                  borderRadius: BorderRadius.circular(25),
                ),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 44,
                  color: accent.withValues(alpha: .28),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
