import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/navigation_service.dart';

/// A page that only says its name.
Route<dynamic> _page(RouteSettings settings) => MaterialPageRoute<void>(
  settings: settings,
  builder:
      (_) => Scaffold(body: Text('${settings.name} ${settings.arguments}')),
);

void main() {
  testWidgets('a chat opens straight above home, whatever was open: one Back '
      'lands on home', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        home: const Scaffold(body: Text('home')),
        onGenerateRoute: _page,
      ),
    );

    // A chat, a profile over it, then (say, from a notification) the same
    // chat again and another one.
    NavigationService.openChat('/chat', {'id': 1});
    await tester.pumpAndSettle();
    NavigationService.navigateTo('/profile');
    await tester.pumpAndSettle();
    NavigationService.openChat('/chat', {'id': 1});
    await tester.pumpAndSettle();
    NavigationService.openChat('/chat', {'id': 2});
    await tester.pumpAndSettle();
    expect(find.text('/chat {id: 2}'), findsOneWidget);

    NavigationService.goBack;
    await tester.pumpAndSettle();

    expect(find.text('home'), findsOneWidget);
    expect(NavigationService.navigatorKey.currentState!.canPop(), isFalse);
  });
}
