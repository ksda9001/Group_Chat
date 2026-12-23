// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import 'api.dart';
import 'theme.dart';
import 'ui_errors.dart';

class ServerSetup extends StatefulWidget {
  const ServerSetup({
    super.key,
    required this.builder,
    required this.onToggleTheme,
  });

  final Widget Function(Uri server, VoidCallback changeServer) builder;
  final VoidCallback onToggleTheme;

  @override
  State<ServerSetup> createState() => _ServerSetupState();
}

class _ServerSetupState extends State<ServerSetup> {
  static const _serverPreference = 'chat_server_origin';
  final _preferences = SharedPreferencesAsync();
  final _address = TextEditingController();
  Uri? _server;
  bool _ready = false;
  bool _saving = false;
  ApiFailure? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Uri? saved;
    try {
      saved = httpsServer(
        await _preferences.getString(_serverPreference) ?? '',
      );
    } on Exception {
      // The app can still connect for this session if preferences are unavailable.
    }
    if (!mounted) return;
    setState(() {
      _server = saved;
      _address.text = saved?.toString() ?? '';
      _ready = true;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final server = httpsServer(_address.text);
    if (server == null) {
      setState(() => _error = const ApiFailure('invalid_server_address'));
      return;
    }
    setState(() => _saving = true);
    try {
      await _preferences.setString(_serverPreference, server.toString());
    } on Exception {
      // Still apply the selected address for this session.
    }
    if (!mounted) return;
    setState(() {
      _server = server;
      _saving = false;
      _error = null;
    });
  }

  void _edit() => setState(() => _server = null);

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final server = _server;
    if (server != null) return widget.builder(server, _edit);
    if (!_ready) return const Scaffold(body: Center(child: ActionProgress()));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Mark(Icons.dns_outlined),
                        ThemeToggle(onPressed: widget.onToggleTheme),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      strings.connectServer,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      strings.connectServerHint,
                      style: TextStyle(color: context.colors.muted),
                    ),
                    const SizedBox(height: 19),
                    FieldLabel(
                      strings.serverAddress,
                      child: TextField(
                        controller: _address,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _save(),
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          hintText: 'https://chat.example.com',
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Notice(_error!.message(strings), error: true),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const ActionProgress()
                          : Text(strings.continueSetup),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
