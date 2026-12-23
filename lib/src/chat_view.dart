// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'chat_controller.dart';
import 'models.dart';
import 'theme.dart';

class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.controller, required this.onLeave});

  final ChatController controller;
  final VoidCallback onLeave;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _draft = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _preview = false;
  bool _sending = false;
  bool _leaving = false;
  String? _error;
  String? _lastMessage;

  ChatController get _chat => widget.controller;

  @override
  void initState() {
    super.initState();
    _chat.addListener(_chatUpdated);
    _chat.start();
  }

  @override
  void dispose() {
    _chat.removeListener(_chatUpdated);
    _draft.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _chatUpdated() {
    final messages = _chat.messages;
    final latest = messages.lastOrNull?.stored;
    final nearBottom =
        !_scroll.hasClients || _scroll.position.extentAfter < 100;
    if (latest != null &&
        latest.envelope.id != _lastMessage &&
        (nearBottom || latest.memberId == _chat.member.memberId)) {
      _scrollToEnd();
    }
    _lastMessage = latest?.envelope.id;
    if (mounted) setState(() {});
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final text = _draft.text;
    if (_sending ||
        text.trim().isEmpty ||
        _chat.phase != ConnectionPhase.ready) {
      return;
    }
    if (text.characters.length > 2000) {
      setState(() => _error = '每条消息最多可输入 2,000 个字符。');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await _chat.send(text);
      if (!mounted) return;
      if (_draft.text == text) _draft.clear();
      setState(() => _preview = false);
      _scrollToEnd();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.text);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    widget.onLeave();
  }

  void _insert(String prefix, [String suffix = '', String placeholder = '']) {
    final value = _draft.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : start;
    final chosen = selection.isValid && !selection.isCollapsed
        ? selection.textInside(value.text)
        : placeholder;
    final newText = value.text.replaceRange(
      start,
      end,
      '$prefix$chosen$suffix',
    );
    final caret = start + prefix.length;
    setState(() => _preview = false);
    _draft.value = TextEditingValue(
      text: newText,
      selection: chosen.isEmpty
          ? TextSelection.collapsed(offset: caret)
          : TextSelection(
              baseOffset: caret,
              extentOffset: caret + chosen.length,
            ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  Future<void> _emojiPicker() async {
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '插入 Emoji',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 13),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      for (final emoji in const [
                        '😀',
                        '😂',
                        '😊',
                        '😍',
                        '🤔',
                        '😅',
                        '🥳',
                        '😎',
                        '👍',
                        '👋',
                        '🙏',
                        '👏',
                        '💪',
                        '🫶',
                        '🙌',
                        '✌️',
                        '❤️',
                        '💜',
                        '✨',
                        '🎉',
                        '🔥',
                        '💯',
                        '✅',
                        '🚀',
                        '👀',
                        '💬',
                        '⭐',
                        '🌈',
                        '☕',
                        '🍀',
                        '🎵',
                        '🤝',
                      ])
                        IconButton(
                          tooltip: emoji,
                          onPressed: () => Navigator.pop(context, emoji),
                          icon: Text(
                            emoji,
                            style: const TextStyle(fontSize: 25),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (emoji != null && mounted) _insert(emoji);
  }

  @override
  Widget build(BuildContext context) {
    final finished = _chat.phase == ConnectionPhase.ended;
    final items = _chat.messages;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 640;
        final gutter = wide ? 28.0 : 13.0;
        return Column(
          children: [
            _roomHeader(gutter),
            if (finished)
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 14, gutter, 0),
                child: _ChatColumn(
                  child: Notice(_chat.endedMessage!, error: true),
                ),
              ),
            Expanded(
              child: items.isEmpty
                  ? _emptyState()
                  : ListView.builder(
                      controller: _scroll,
                      padding: EdgeInsets.fromLTRB(gutter, 24, gutter, 20),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final own =
                            item.stored.memberId == _chat.member.memberId;
                        return _ChatColumn(
                          key: ValueKey(item.stored.envelope.id),
                          child: _Bubble(message: item, own: own),
                        );
                      },
                    ),
            ),
            if (finished)
              Padding(
                padding: const EdgeInsets.all(14),
                child: FilledButton.icon(
                  onPressed: _leave,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('返回加入页面'),
                ),
              )
            else
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, wide ? 20 : 12),
                child: _ChatColumn(child: _composer(wide: wide)),
              ),
          ],
        );
      },
    );
  }

  Widget _roomHeader(double gutter) => Container(
    padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 10),
    decoration: const BoxDecoration(
      color: sidebar,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: _ChatColumn(
      child: Row(
        children: [
          const Mark(Icons.forum_outlined, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _chat.member.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (_chat.phase == ConnectionPhase.ready) ...[
                      const ActivityPulse(
                        child: SizedBox.square(
                          dimension: 6,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(
                        switch (_chat.phase) {
                          ConnectionPhase.connecting => '正在连接',
                          ConnectionPhase.reconnecting => '正在重连',
                          ConnectionPhase.ready =>
                            '${_chat.online} 人在线 · 你是 ${_chat.member.nickname}',
                          ConnectionPhase.ended => '已退出',
                        },
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Tooltip(
            message: '聊天内容在设备上加密',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.lock_outline_rounded, size: 18, color: accent),
            ),
          ),
          IconButton(
            onPressed: _leaving ? null : _leave,
            tooltip: '退出聊天室',
            icon: const Icon(Icons.logout_rounded, size: 20, color: muted),
          ),
        ],
      ),
    ),
  );

  Widget _emptyState() {
    if (_chat.syncing) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
        child: _ChatColumn(
          child: Semantics(
            liveRegion: true,
            label: '正在加载聊天记录',
            child: const ActivityPulse(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 134,
                      height: 38,
                      child: Surface(
                        padding: EdgeInsets.zero,
                        child: SizedBox.shrink(),
                      ),
                    ),
                  ),
                  SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: 174,
                      height: 38,
                      child: Surface(
                        color: selectedSurface,
                        padding: EdgeInsets.zero,
                        child: SizedBox.shrink(),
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

    return const Center(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Mark(Icons.forum_outlined, size: 53),
            SizedBox(height: 16),
            Text(
              '还没有消息',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 8),
            Text(
              '在下方发送第一条消息。',
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer({required bool wide}) => Surface(
    padding: const EdgeInsets.fromLTRB(9, 3, 9, 9),
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _send,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  children: [
                    _format(
                      '粗体',
                      Icons.format_bold_rounded,
                      () => _insert('**', '**', '粗体'),
                    ),
                    _format(
                      '斜体',
                      Icons.format_italic_rounded,
                      () => _insert('*', '*', '斜体'),
                    ),
                    _format(
                      '代码',
                      Icons.code_rounded,
                      () => _insert('`', '`', '代码'),
                    ),
                    _format(
                      '列表',
                      Icons.format_list_bulleted_rounded,
                      () => _insert('\n- ', '', '列表项'),
                    ),
                    _format(
                      '链接',
                      Icons.link_rounded,
                      () => _insert('[', '](https://)', '链接文字'),
                    ),
                    _format(
                      '插入 Emoji',
                      Icons.emoji_emotions_outlined,
                      _emojiPicker,
                    ),
                  ],
                ),
              ),
              _format(
                _preview ? '继续编辑' : '预览 Markdown',
                _preview ? Icons.edit_outlined : Icons.visibility_outlined,
                () {
                  setState(() => _preview = !_preview);
                },
                active: _preview,
              ),
            ],
          ),
          const Divider(height: 1, color: line),
          if (_preview)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58, maxHeight: 138),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: _draft.text.trim().isEmpty
                    ? const Text('输入文字后在这里预览。', style: TextStyle(color: muted))
                    : _RichText(_draft.text, preview: true),
              ),
            )
          else
            TextField(
              controller: _draft,
              focusNode: _focus,
              minLines: 2,
              maxLines: 5,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                hintText: '输入消息…',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.all(10),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(5),
              child: Notice(_error!, error: true),
            ),
          Row(
            children: [
              if (wide)
                Expanded(
                  child: Text(
                    const {
                          TargetPlatform.macOS,
                          TargetPlatform.iOS,
                        }.contains(Theme.of(context).platform)
                        ? '⌘ + Enter  发送'
                        : 'Ctrl + Enter  发送',
                    style: const TextStyle(
                      color: faint,
                      fontFamily: 'Geist Mono',
                      fontSize: 12,
                    ),
                  ),
                )
              else
                const Spacer(),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _draft,
                builder: (context, value, _) => FilledButton.icon(
                  onPressed:
                      _sending ||
                          value.text.trim().isEmpty ||
                          _chat.phase != ConnectionPhase.ready
                      ? null
                      : _send,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  icon: _sending
                      ? const ActionProgress()
                      : const Icon(Icons.send_rounded, size: 16),
                  label: const Text('发送'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _format(
    String tooltip,
    IconData icon,
    VoidCallback action, {
    bool active = false,
  }) => IconButton(
    tooltip: tooltip,
    padding: const EdgeInsets.all(6),
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    onPressed: action,
    color: active ? accent : muted,
    icon: Icon(icon, size: 20),
  );
}

class _ChatColumn extends StatelessWidget {
  const _ChatColumn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.center,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: child,
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.own});

  final ChatMessage message;
  final bool own;

  @override
  Widget build(BuildContext context) {
    final meta = message.stored;
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(meta.sentAt));
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.only(bottom: 15),
        child: Align(
          alignment: own ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (constraints.maxWidth * .91).clamp(0.0, 640.0),
            ),
            child: Column(
              crossAxisAlignment: own
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 5, left: 2, right: 2),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: meta.nickname,
                          style: TextStyle(
                            color: own ? accent : ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        TextSpan(
                          text: '  ·  $time',
                          style: const TextStyle(
                            color: muted,
                            fontFamily: 'Geist Mono',
                          ),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: own ? selectedSurface : panel,
                    border: Border.all(
                      color: own ? const Color(0xff3c534c) : line,
                    ),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(14),
                      topRight: const Radius.circular(14),
                      bottomLeft: Radius.circular(own ? 14 : 4),
                      bottomRight: Radius.circular(own ? 4 : 14),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    child: message.markdown == null
                        ? const Text(
                            '无法解密这条消息',
                            style: TextStyle(color: danger),
                          )
                        : _RichText(message.markdown!),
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

class _RichText extends StatelessWidget {
  const _RichText(this.markdown, {this.preview = false});

  final String markdown;
  final bool preview;

  Future<void> _open(BuildContext context, Uri? uri) async {
    if (uri == null ||
        !const {'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return;
    }
    if (!await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
          webOnlyWindowName: '_blank',
        ) &&
        context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开链接。')));
    }
  }

  @override
  Widget build(BuildContext context) => MarkdownBody(
    data: markdown,
    selectable: !preview,
    fitContent: true,
    softLineBreak: true,
    onTapLink: preview
        ? null
        : (_, href, _) => _open(context, Uri.tryParse(href ?? '')),
    imageBuilder: (uri, title, alt) => preview
        ? Text(alt ?? '图片链接')
        : TextButton.icon(
            onPressed: () => _open(context, uri),
            icon: const Icon(Icons.image_outlined, size: 16),
            label: Text(alt == null || alt.isEmpty ? '打开图片链接' : alt),
          ),
    styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: const TextStyle(color: ink, fontSize: 14, height: 1.52),
      a: const TextStyle(color: accent, decoration: TextDecoration.underline),
      code: const TextStyle(
        color: accent,
        fontFamily: 'Geist Mono',
        fontSize: 13,
      ),
      codeblockDecoration: BoxDecoration(
        color: input,
        borderRadius: BorderRadius.circular(8),
      ),
      blockquoteDecoration: BoxDecoration(
        color: input.withValues(alpha: .55),
        border: const Border(left: BorderSide(color: accent, width: 3)),
      ),
    ),
  );
}
