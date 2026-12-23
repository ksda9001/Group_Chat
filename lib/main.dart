import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'src/admin_view.dart';
import 'src/api.dart';
import 'src/chat_controller.dart';
import 'src/chat_view.dart';
import 'src/join_view.dart';
import 'src/models.dart';
import 'src/server_setup.dart';
import 'src/theme.dart';

void main() {
  final base = serverBase();
  final invite = kIsWeb && base != null
      ? Invitation.parse(Uri.base.toString(), base)
      : null;
  final admin = kIsWeb && Uri.base.path == '/admin';
  usePathUrlStrategy();
  runApp(GroupChatApp(base: base, initialInvite: invite, showAdmin: admin));
}

class GroupChatApp extends StatelessWidget {
  const GroupChatApp({
    super.key,
    required this.base,
    this.initialInvite,
    this.showAdmin = false,
  });

  final Uri? base;
  final Invitation? initialInvite;
  final bool showAdmin;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '密语 · Group Chat',
    debugShowCheckedModeBanner: false,
    theme: chatTheme(),
    home: base != null
        ? _Workspace(
            base: base!,
            initialInvite: initialInvite,
            showAdmin: showAdmin,
          )
        : ServerSetup(
            builder: (selected, changeServer) => _Workspace(
              key: ValueKey(selected),
              base: selected,
              initialInvite: null,
              showAdmin: false,
              onChangeServer: changeServer,
            ),
          ),
  );
}

class _Workspace extends StatefulWidget {
  const _Workspace({
    super.key,
    required this.base,
    required this.initialInvite,
    required this.showAdmin,
    this.onChangeServer,
  });

  final Uri base;
  final Invitation? initialInvite;
  final bool showAdmin;
  final VoidCallback? onChangeServer;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  late final _api = ChatApi(widget.base);
  late int _tab = widget.showAdmin ? 1 : 0;
  late Invitation? _lastInvite = widget.initialInvite;
  ChatController? _chat;

  void _join(MemberSession session, Invitation invitation) {
    setState(() {
      _lastInvite = invitation;
      _chat = ChatController(_api, session, invitation);
    });
  }

  void _leave() {
    final chat = _chat;
    if (chat == null) return;
    unawaited(chat.leave());
    setState(() => _chat = null);
    // Unmount the listening view before disposing its controller.
    WidgetsBinding.instance.addPostFrameCallback((_) => chat.dispose());
  }

  void _navigate(int index) {
    FocusScope.of(context).unfocus();
    setState(() => _tab = index);
  }

  @override
  void dispose() {
    _chat?.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 740;
          final chat = _chat;
          final joinLabel = chat == null ? '加入聊天室' : '当前聊天室';
          final tabs = IndexedStack(
            index: _tab,
            sizing: StackFit.expand,
            children: [
              if (chat == null)
                JoinView(api: _api, initialInvite: _lastInvite, onJoin: _join)
              else
                ChatView(controller: chat, onLeave: _leave),
              AdminView(api: _api),
            ],
          );
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (desktop && (chat == null || _tab == 1))
                _DesktopHeader(_tab == 0 ? '加入聊天室' : '聊天室管理'),
              Expanded(child: tabs),
            ],
          );
          if (desktop) {
            return Row(
              children: [
                _desktopNav(joinLabel),
                Expanded(child: content),
              ],
            );
          }
          return Column(
            children: [
              _mobileNav(joinLabel),
              Expanded(child: content),
            ],
          );
        },
      ),
    ),
  );

  Widget _desktopNav(String joinLabel) => Container(
    width: 223,
    padding: const EdgeInsets.fromLTRB(15, 20, 15, 17),
    decoration: const BoxDecoration(
      color: sidebar,
      border: Border(right: BorderSide(color: line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(left: 6), child: _Brand()),
        const SizedBox(height: 43),
        _NavItem(
          Icons.forum_outlined,
          joinLabel,
          active: _tab == 0,
          onTap: () => _navigate(0),
        ),
        const SizedBox(height: 6),
        _NavItem(
          Icons.admin_panel_settings_outlined,
          '房间管理',
          active: _tab == 1,
          onTap: () => _navigate(1),
        ),
        const Spacer(),
        if (widget.onChangeServer != null)
          _NavItem(
            Icons.settings_outlined,
            '更换服务器',
            active: false,
            onTap: widget.onChangeServer!,
          ),
        const Divider(color: line),
        const Padding(
          padding: EdgeInsets.fromLTRB(8, 10, 0, 1),
          child: Row(
            children: [
              Icon(Icons.verified_user_outlined, size: 16, color: mint),
              SizedBox(width: 8),
              Text('消息端到端加密', style: TextStyle(color: muted, fontSize: 12)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _mobileNav(String joinLabel) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
    decoration: const BoxDecoration(
      color: sidebar,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        const _Brand(compact: true),
        const Spacer(),
        if (widget.onChangeServer != null)
          IconButton(
            tooltip: '更换服务器',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onChangeServer,
            icon: const Icon(Icons.settings_outlined, size: 18, color: muted),
          ),
        Flexible(
          flex: 4,
          child: _NavItem(
            Icons.forum_outlined,
            joinLabel,
            compact: true,
            active: _tab == 0,
            onTap: () => _navigate(0),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          flex: 4,
          child: _NavItem(
            Icons.admin_panel_settings_outlined,
            '房间管理',
            compact: true,
            active: _tab == 1,
            onTap: () => _navigate(1),
          ),
        ),
      ],
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Mark(Icons.chat_bubble_outline_rounded, size: compact ? 32 : 40),
      SizedBox(width: compact ? 6 : 11),
      const Text(
        '密语',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    ],
  );
}

class _DesktopHeader extends StatelessWidget {
  const _DesktopHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Container(
    height: 69,
    padding: const EdgeInsets.symmetric(horizontal: 32),
    alignment: Alignment.centerLeft,
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.icon,
    this.text, {
    required this.active,
    required this.onTap,
    this.compact = false,
  });

  final IconData icon;
  final String text;
  final bool active;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? accent : muted;
    return Semantics(
      selected: active,
      button: true,
      child: Material(
        color: active ? const Color(0xff2c2140) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 12,
              vertical: compact ? 9 : 12,
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Icon(icon, color: color, size: compact ? 17 : 20),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: compact ? 12 : 14,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
