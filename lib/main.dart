import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n/strings.dart';
import 'src/admin_view.dart';
import 'src/api.dart';
import 'src/chat_controller.dart';
import 'src/chat_view.dart';
import 'src/join_view.dart';
import 'src/models.dart';
import 'src/public_board_join_view.dart';
import 'src/server_setup.dart';
import 'src/theme.dart';

const _nativeAppName = 'Message';

void main() {
  final base = serverBase();
  final admin = kIsWeb && Uri.base.path == '/admin';
  usePathUrlStrategy();
  runApp(GroupChatApp(base: base, showAdmin: admin));
}

class GroupChatApp extends StatefulWidget {
  const GroupChatApp({super.key, required this.base, this.showAdmin = false});

  final Uri? base;
  final bool showAdmin;

  @override
  State<GroupChatApp> createState() => _GroupChatAppState();
}

class _GroupChatAppState extends State<GroupChatApp> {
  static const _themePreference = 'light_theme';
  late final _preferences = SharedPreferencesAsync();
  Future<void> _themeSaved = Future.value();
  bool _light = false;
  bool _changedTheme = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTheme());
  }

  Future<void> _loadTheme() async {
    try {
      final light = await _preferences.getBool(_themePreference) ?? false;
      if (mounted && !_changedTheme && light != _light) {
        setState(() => _light = light);
      }
    } catch (_) {
      // Keep the default theme for this session.
    }
  }

  void _toggleTheme() {
    setState(() {
      _changedTheme = true;
      _light = !_light;
    });
    final light = _light;
    _themeSaved = _themeSaved.then((_) async {
      try {
        await _preferences.setBool(_themePreference, light);
      } catch (_) {
        // The selected theme stays active for this session.
      }
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    onGenerateTitle: (context) =>
        kIsWeb ? context.strings.appTitle : _nativeAppName,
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
    theme: chatTheme(light: true),
    darkTheme: chatTheme(),
    themeMode: _light ? ThemeMode.light : ThemeMode.dark,
    builder: (context, child) =>
        Localizations.localeOf(context).languageCode == 'ja'
        ? Theme(
            data: chatTheme(japanese: true, light: _light),
            child: child!,
          )
        : child!,
    home: widget.base != null
        ? _Workspace(
            base: widget.base!,
            showAdmin: widget.showAdmin,
            onToggleTheme: _toggleTheme,
          )
        : ServerSetup(
            onToggleTheme: _toggleTheme,
            builder: (selected, changeServer) => _Workspace(
              key: ValueKey(selected),
              base: selected,
              showAdmin: false,
              onChangeServer: changeServer,
              onToggleTheme: _toggleTheme,
            ),
          ),
  );
}

enum _Destination { publicBoard, privateRoom, admin, server }

class _Workspace extends StatefulWidget {
  const _Workspace({
    super.key,
    required this.base,
    required this.showAdmin,
    required this.onToggleTheme,
    this.onChangeServer,
  });

  final Uri base;
  final bool showAdmin;
  final VoidCallback onToggleTheme;
  final VoidCallback? onChangeServer;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  late final _api = ChatApi(widget.base);
  late _Destination _tab = widget.showAdmin
      ? _Destination.admin
      : _Destination.privateRoom;
  final _tabStack = GlobalKey();
  String? _lastRoomName;
  String? _lastPublicNickname;
  ChatController? _privateChat;
  ChatController? _publicChat;

  void _join(
    MemberSession session,
    String roomKey, {
    bool publicBoard = false,
  }) {
    final chat = ChatController(_api, session, roomKey);
    setState(() {
      if (publicBoard) {
        _lastPublicNickname = session.nickname;
        _publicChat = chat;
      } else {
        _lastRoomName = session.roomName;
        _privateChat = chat;
      }
    });
  }

  void _leave({bool publicBoard = false}) {
    final chat = publicBoard ? _publicChat : _privateChat;
    if (chat == null) return;
    unawaited(chat.leave());
    setState(() {
      if (publicBoard) {
        _publicChat = null;
      } else {
        _privateChat = null;
      }
    });
    // Unmount the listening view before disposing its controller.
    WidgetsBinding.instance.addPostFrameCallback((_) => chat.dispose());
  }

  void _navigate(_Destination destination) {
    FocusScope.of(context).unfocus();
    if (destination == _Destination.server) {
      widget.onChangeServer?.call();
      return;
    }
    setState(() => _tab = destination);
  }

  @override
  void dispose() {
    _publicChat?.dispose();
    _privateChat?.dispose();
    _api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 768;
          final chat = _privateChat;
          final publicChat = _publicChat;
          final strings = context.strings;
          final joinLabel = chat == null
              ? strings.joinRoom
              : strings.currentRoom;
          final tabs = IndexedStack(
            key: _tabStack,
            index: _tab.index,
            sizing: StackFit.expand,
            children: [
              if (publicChat == null)
                PublicBoardJoinView(
                  api: _api,
                  initialNickname: _lastPublicNickname,
                  onJoin: (session, roomKey) =>
                      _join(session, roomKey, publicBoard: true),
                )
              else
                ChatView(
                  controller: publicChat,
                  publicBoard: true,
                  onLeave: () => _leave(publicBoard: true),
                ),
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
    decoration: BoxDecoration(
      color: context.colors.sidebar,
      border: Border(right: BorderSide(color: context.colors.line)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(padding: EdgeInsets.only(left: 7), child: _Brand()),
        const SizedBox(height: 40),
        _NavItem(
          Icons.public_rounded,
          context.strings.publicBoard,
          active: _tab == _Destination.publicBoard,
          onTap: () => _navigate(_Destination.publicBoard),
        ),
        const SizedBox(height: 6),
        _NavItem(
          Icons.forum_outlined,
          joinLabel,
          active: _tab == _Destination.privateRoom,
          onTap: () => _navigate(_Destination.privateRoom),
        ),
        const SizedBox(height: 6),
        _NavItem(
          Icons.admin_panel_settings_outlined,
          context.strings.roomManagement,
          active: _tab == _Destination.admin,
          onTap: () => _navigate(_Destination.admin),
        ),
        const Spacer(),
        if (widget.onChangeServer != null)
          _NavItem(
            Icons.settings_outlined,
            context.strings.changeServer,
            active: false,
            onTap: widget.onChangeServer!,
          ),
        const Divider(),
        Row(
          children: [
            const SizedBox(width: 8),
            Icon(
              _tab == _Destination.publicBoard
                  ? Icons.public_rounded
                  : Icons.lock_outline_rounded,
              size: 17,
              color: context.colors.accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _tab == _Destination.publicBoard
                    ? context.strings.publicVisibility
                    : context.strings.endToEndEncryption,
                style: TextStyle(color: context.colors.muted, fontSize: 13),
              ),
            ),
            ThemeToggle(onPressed: widget.onToggleTheme),
          ],
        ),
      ],
    ),
  );

  Widget _mobileNav(String joinLabel) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(17, 7, 12, 7),
    decoration: BoxDecoration(
      color: context.colors.sidebar,
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
    child: Row(
      children: [
        const _Brand(compact: true),
        const Spacer(),
        ThemeToggle(onPressed: widget.onToggleTheme),
        PopupMenuButton<_Destination>(
          tooltip: context.strings.navigationMenu,
          color: context.colors.panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: context.colors.line),
          ),
          icon: const Icon(Icons.menu_rounded, size: 23),
          onSelected: _navigate,
          itemBuilder: (context) => [
            CheckedPopupMenuItem(
              value: _Destination.publicBoard,
              checked: _tab == _Destination.publicBoard,
              child: Text(context.strings.publicBoard),
            ),
            CheckedPopupMenuItem(
              value: _Destination.privateRoom,
              checked: _tab == _Destination.privateRoom,
              child: Text(joinLabel),
            ),
            CheckedPopupMenuItem(
              value: _Destination.admin,
              checked: _tab == _Destination.admin,
              child: Text(context.strings.roomManagement),
            ),
            if (widget.onChangeServer != null)
              PopupMenuItem(
                value: _Destination.server,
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
        kIsWeb ? context.strings.appName : _nativeAppName,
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
    final colors = context.colors;
    final color = active ? colors.accent : colors.muted;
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
              color: active ? colors.selectedSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: active ? colors.selectedBorder : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 2,
                  height: 16,
                  child: ColoredBox(
                    color: active ? colors.accent : Colors.transparent,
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
