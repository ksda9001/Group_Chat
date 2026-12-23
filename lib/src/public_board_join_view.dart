// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import 'api.dart';
import 'models.dart';
import 'theme.dart';
import 'ui_errors.dart';

class PublicBoardJoinView extends StatefulWidget {
  const PublicBoardJoinView({
    super.key,
    required this.api,
    this.initialNickname,
    required this.onJoin,
  });

  final ChatApi api;
  final String? initialNickname;
  final void Function(MemberSession, String) onJoin;

  @override
  State<PublicBoardJoinView> createState() => _PublicBoardJoinViewState();
}

class _PublicBoardJoinViewState extends State<PublicBoardJoinView> {
  late final _nickname = TextEditingController(text: widget.initialNickname);
  ApiFailure? _error;
  bool _joining = false;

  Future<void> _join() async {
    if (_joining) return;
    final nickname = _nickname.text.trim();
    if (nickname.isEmpty) {
      setState(() => _error = const ApiFailure('enter_username'));
      return;
    }
    setState(() {
      _joining = true;
      _error = null;
    });
    try {
      final joined = await widget.api.joinPublicBoard(nickname);
      if (mounted) widget.onJoin(joined.session, joined.roomKey);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            wide ? (constraints.maxHeight * .13).clamp(36.0, 124.0) : 27,
            20,
            32,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Entrance(
                child: Surface(
                  shadow: wide,
                  padding: EdgeInsets.all(wide ? 30 : 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Mark(Icons.public_rounded),
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        header: true,
                        child: Text(
                          strings.publicBoard,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.publicBoardHint,
                        style: TextStyle(
                          color: context.colors.muted,
                          height: 1.55,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FieldLabel(
                        strings.username,
                        child: TextField(
                          controller: _nickname,
                          enabled: !_joining,
                          maxLength: 24,
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => _join(),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(
                              Icons.person_outline_rounded,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 9),
                        Notice(_error!.message(strings), error: true),
                      ],
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _joining ? null : _join,
                        child: _joining
                            ? const ActionProgress()
                            : Text(strings.enterRoom),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
