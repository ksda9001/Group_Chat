import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'l10n/strings.dart';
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
  final admin = kIsWeb && Uri.base.path == '/admin';
  usePathUrlStrategy();
  runApp(GroupChatApp(base: base, showAdmin: admin));
}

class GroupChatApp extends StatelessWidget {
  const GroupChatApp({super.key, required this.base, this.showAdmin = false});

  final Uri? base;
  final bool showAdmin;

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) => context.strings.appTitle,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    localeListResolutionCallback: (preferred, supported) {
      for (final preference in preferred ?? const <Locale>[]) {
        for (final locale in supported) {
          if (locale.languageCode == preference.languageCode) return locale;
        }
      }
      return supported.first;
    },
    debugShowCheckedModeBanner: false,
    theme: chatTheme(),
    builder: (context, child) =>
        Localizations.localeOf(context).languageCode == 'ja'
        ? Theme(data: chatTheme(japanese: true), child: child!)
        : child!,
    home: base != null
        ? _Workspace(base: base!, showAdmin: showAdmin)
        : ServerSetup(
            builder: (selected, changeServer) => _Workspace(
              key: ValueKey(selected),
              base: selected,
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
    required this.showAdmin,
    this.onChangeServer,
  });

  final Uri base;
  final bool showAdmin;
  final VoidCallback? onChangeServer;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  late final _api = ChatApi(widget.base);
  late int _tab = widget.showAdmin ? 1 : 0;
  String? _lastRoomName;
  ChatController? _chat;

  void _join(MemberSession session, String roomKey) {
    setState(() {
      _lastRoomName = session.roomName;
      _chat = ChatController(_api, session, roomKey);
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
          final desktop = constraints.maxWidth >= 768;
          final chat = _chat;
          final strings = context.strings;
          final joinLabel = chat == null
              ? strings.joinRoom
              : strings.currentRoom;
          final tabs = IndexedStack(
            index: _tab,
            sizing: StackFit.expand,
            children: [
              if (chat == null)
                JoinView(
                  api: _api,
                  initialRoomName: _lastRoomName,
                  onJoin: _join,
                )
              else
                ChatView(controller: chat, onLeave: _leave),
              AdminView(api: _api),
            ],
          );
          if (desktop) {
            return Row(
              children: [
                _desktopNav(joinLabel),
                Expanded(child: tabs),
              ],
            );
          }
          return Column(
            children: [
              _mobileNav(joinLabel),
              Expanded(child: tabs),
            ],
          );
        },
      ),
    ),
  );

  Widget _desktopNav(String joinLabel) => Container(
    width: 216,
    padding: const EdgeInsets.fromLTRB(16, 23, 16, 18),
    decoration: const BoxDecoration(
      color: sidebar,
      border: Border(right: BorderSide(color: line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(left: 7), child: _Brand()),
        const SizedBox(height: 40),
        _NavItem(
          Icons.forum_outlined,
          joinLabel,
          active: _tab == 0,
          onTap: () => _navigate(0),
        ),
        const SizedBox(height: 6),
        _NavItem(
          Icons.admin_panel_settings_outlined,
          context.strings.roomManagement,
          active: _tab == 1,
          onTap: () => _navigate(1),
        ),
        const Spacer(),
        if (widget.onChangeServer != null)
          _NavItem(
            Icons.settings_outlined,
            context.strings.changeServer,
            active: false,
            onTap: widget.onChangeServer!,
          ),
        const Divider(color: line),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 0, 1),
          child: Row(
            children: [
              const Icon(Icons.lock_outline_rounded, size: 17, color: accent),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  context.strings.endToEndEncryption,
                  style: const TextStyle(color: muted, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _mobileNav(String joinLabel) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(17, 7, 12, 7),
    decoration: const BoxDecoration(
      color: sidebar,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        const _Brand(compact: true),
        const Spacer(),
        PopupMenuButton<int>(
          tooltip: context.strings.navigationMenu,
          color: panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: line),
          ),
          icon: const Icon(Icons.menu_rounded, size: 23),
          onSelected: (value) {
            if (value == 2) {
              widget.onChangeServer?.call();
            } else {
              _navigate(value);
            }
          },
          itemBuilder: (context) => [
            CheckedPopupMenuItem(
              value: 0,
              checked: _tab == 0,
              child: Text(joinLabel),
            ),
            CheckedPopupMenuItem(
              value: 1,
              checked: _tab == 1,
              child: Text(context.strings.roomManagement),
            ),
            if (widget.onChangeServer != null)
              PopupMenuItem(
                value: 2,
                child: Text(context.strings.changeServer),
              ),
          ],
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
      Mark(
        Icons.chat_bubble_outline_rounded,
        size: compact ? 33 : 39,
        filled: true,
      ),
      const SizedBox(width: 10),
      Text(
        context.strings.appName,
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.icon,
    this.text, {
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String text;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? accent : muted;
    return Semantics(
      selected: active,
      button: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
            decoration: BoxDecoration(
              color: active ? selectedSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: active ? const Color(0xff384842) : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 2,
                  height: 16,
                  child: ColoredBox(
                    color: active ? accent : Colors.transparent,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(icon, color: color, size: 18),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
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
