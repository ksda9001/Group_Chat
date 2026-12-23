// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:group_chat/l10n/strings.dart';
import 'package:group_chat/src/api.dart';
import 'package:group_chat/src/chat_controller.dart';
import 'package:group_chat/src/chat_view.dart';
import 'package:group_chat/src/models.dart';

class _HistoryController extends ChatController {
  _HistoryController(ChatApi api, MemberSession member, this.messages)
    : super(api, member, 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');

  @override
  final List<ChatMessage> messages;

  @override
  void start() {}
}

void main() {
  testWidgets('aligns messages from previous sessions with the same nickname', (
    tester,
  ) async {
    const current = MemberSession(
      roomId: 'room',
      token: 'token',
      memberId: 'new-session',
      nickname: 'Lin',
      roomName: 'Test room',
    );
    final api = ChatApi(Uri.parse('https://chat.example.com'));
    final controller = _HistoryController(api, current, [
      for (final (index, (sender, nickname)) in [
        ('old-session', 'Lin'),
        ('another-session', 'LIN'),
        ('guest-session', 'Aki'),
        ('new-session', 'Lin'),
      ].indexed)
        ChatMessage(
          StoredMessage(
            sequence: index,
            memberId: sender,
            nickname: nickname,
            sentAt: DateTime(2026, 1, 1),
            envelope: Envelope(sender, '', ''),
          ),
          'Message $index',
        ),
    ]);
    addTearDown(api.close);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatView(controller: controller, onLeave: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder alignedMessage(String sender, Alignment expected) => find.descendant(
      of: find.byKey(ValueKey(sender)),
      matching: find.byWidgetPredicate(
        (widget) => widget is Align && widget.alignment == expected,
      ),
    );

    expect(
      alignedMessage('old-session', Alignment.centerRight),
      findsOneWidget,
    );
    expect(
      alignedMessage('another-session', Alignment.centerRight),
      findsOneWidget,
    );
    expect(
      alignedMessage('guest-session', Alignment.centerLeft),
      findsOneWidget,
    );
    expect(
      alignedMessage('new-session', Alignment.centerRight),
      findsOneWidget,
    );
  });
}
