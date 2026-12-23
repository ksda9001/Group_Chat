import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:group_chat/main.dart';

void main() {
  void setPreferences(WidgetTester tester, List<Locale> locales) {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.localesTestValue = locales;
    addTearDown(dispatcher.clearLocalesTestValue);
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  final server = Uri.parse('https://chat.example.com');

  testWidgets('uses the first supported language and updates validation', (
    tester,
  ) async {
    setPreferences(tester, const [
      Locale('fr', 'CA'),
      Locale('en', 'GB'),
      Locale('ja'),
    ]);
    await tester.pumpWidget(GroupChatApp(base: server));
    await tester.pumpAndSettle();

    expect(find.text('Room name'), findsOneWidget);
    final submit = find.text('Verify password');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter the room name.'), findsOneWidget);

    tester.binding.platformDispatcher.localesTestValue = const [
      Locale('ja', 'JP'),
      Locale('en', 'US'),
    ];
    await tester.pumpAndSettle();
    expect(find.text('ルーム名'), findsOneWidget);
    expect(find.text('ルーム名を入力してください。'), findsOneWidget);
    expect(find.text('Enter the room name.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses Chinese when no preferred language is supported', (
    tester,
  ) async {
    setPreferences(tester, const [Locale('fr', 'CA'), Locale('ko', 'KR')]);
    await tester.pumpWidget(GroupChatApp(base: server, showAdmin: true));
    await tester.pumpAndSettle();

    expect(find.text('管理员登录'), findsOneWidget);
    expect(find.text('管理员密码'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
