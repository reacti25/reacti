// The "Your @name" screen after the sign-up code: one tap keeps the suggested
// name without a server call; a typed name is checked, saved, then the app
// opens. A refused name keeps the user on the screen with the reason.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/presentation/signup_username/signup_username_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  /// Names the screen asked the server about, in order.
  late List<String> checked;

  /// Names the screen asked the server to store, in order.
  late List<String> saved;

  /// How many times the screen said it is done.
  late int done;

  /// What the fake server answers: null means "fine".
  String? checkAnswer;
  String? saveAnswer;

  const field = Key('signup-username-field');
  const continueButton = Key('signup-username-continue');

  setUp(() {
    checked = [];
    saved = [];
    done = 0;
    checkAnswer = null;
    saveAnswer = null;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: SignupUsernameScreen(
                suggested: 'dana.levi',
                check: (name) async {
                  checked.add(name);
                  return checkAnswer;
                },
                save: (name) async {
                  saved.add(name);
                  return saveAnswer;
                },
                onDone: () => done++,
              ),
            ),
      ),
    );
    await tester.pump();
  }

  /// Types [name] and waits out the pause before the free/taken check.
  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(field), name);
    await tester.pump(SignupUsernameScreen.checkDelay);
    await tester.pump();
  }

  testWidgets('shows the suggested name, ready to keep', (tester) async {
    await pumpScreen(tester);

    expect(find.text('dana.levi'), findsOneWidget);
    expect(checked, isEmpty);
  });

  testWidgets('Continue keeps the suggested name without a server call', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byKey(continueButton));
    await tester.pump();

    expect(saved, isEmpty);
    expect(done, 1);
  });

  testWidgets('a free name is checked, saved, and then the app opens', (
    tester,
  ) async {
    await pumpScreen(tester);

    await typeName(tester, '@Dana16');
    expect(checked, ['dana16']);
    expect(find.text('@dana16 is free'), findsOneWidget);

    await tester.tap(find.byKey(continueButton));
    await tester.pump();

    expect(saved, ['dana16']);
    expect(done, 1);
  });

  testWidgets('a taken name shows the reason from the server', (tester) async {
    checkAnswer = 'That name is taken.';
    await pumpScreen(tester);

    await typeName(tester, 'dana');

    expect(find.text('That name is taken.'), findsOneWidget);
    expect(done, 0);
  });

  testWidgets('a badly shaped name is refused without asking the server', (
    tester,
  ) async {
    await pumpScreen(tester);

    await typeName(tester, 'd!');
    await tester.tap(find.byKey(continueButton));
    await tester.pump();

    expect(checked, isEmpty);
    expect(saved, isEmpty);
    expect(done, 0);
  });

  testWidgets('a refused save keeps the user here with the reason', (
    tester,
  ) async {
    saveAnswer = 'That name was just taken.';
    await pumpScreen(tester);

    await typeName(tester, 'dana16');
    await tester.tap(find.byKey(continueButton));
    await tester.pump();

    expect(find.text('That name was just taken.'), findsOneWidget);
    expect(done, 0);
  });

  testWidgets('typing the suggested name again asks nothing', (tester) async {
    await pumpScreen(tester);

    await typeName(tester, 'dana16');
    await typeName(tester, 'dana.levi');

    expect(checked, ['dana16']);
  });
}
