// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'theme.dart';

class ServerSetup extends StatefulWidget {
  const ServerSetup({super.key, required this.builder});

  final Widget Function(Uri server, VoidCallback changeServer) builder;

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
  String? _error;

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
      setState(
        () => _error = '请输入部署后的 HTTPS 站点地址，例如 https://chat.example.com。',
      );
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
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Mark(Icons.dns_outlined),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      '连接聊天室服务器',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '填写已部署的密语网站地址。之后可在设置中更换。',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 19),
                    FieldLabel(
                      '服务器地址',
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
                      Notice(_error!, error: true),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const ActionProgress()
                          : const Text('继续'),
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
