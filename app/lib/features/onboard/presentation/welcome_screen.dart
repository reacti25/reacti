import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';

/// The single pre-login screen: what Reacti does, and a way in.
///
/// Replaces the three-slide onboarding carousel
/// (docs/PLAN-onboarding-walkthrough-2026-08-15.md, T4). The carousel
/// explained the product in words, over stock art, before the user had an
/// account, while the Demo Reacti now *shows* the same thing on the other
/// side of signup and the coach-mark tour teaches the mechanics.
///
/// Visual refresh (Phase C): the logo, a two-line headline, one short
/// paragraph saying what happens when a friend opens your photo, then a lime
/// "Create account" button and a plain "I already have an account" one. Every colour comes from the theme,
/// so the headline reads on the light canvas too (it used to be fixed white).
class WelcomeScreen extends StatelessWidget {
  /// Creates the welcome screen.
  ///
  /// When [fromLogin] is true it was pushed from the login screen as a
  /// re-readable explainer, so the button simply pops instead of consuming
  /// the first-run flag.
  const WelcomeScreen({super.key, this.fromLogin = false});

  /// Whether this was opened from login rather than as first-run.
  final bool fromLogin;

  /// The headline, two short sentences on two lines.
  static const String headline = 'Send a photo.\nGet their real reaction back.';

  /// The one paragraph under the headline: what opening a photo does.
  static const String explainer =
      'Photos arrive sealed. When a friend opens one, their front camera '
      'records a short reaction and sends it back to you.';

  /// Leaves the welcome screen for the login screen ("I already have an
  /// account").
  ///
  /// From login it only pops back. As first run it marks first run over (the
  /// moment the user chooses to continue) and makes login the bottom screen.
  void _logIn(BuildContext context) {
    if (fromLogin) {
      Navigator.of(context).pop();
      return;
    }
    appData.write(kKeyIsFirstTime, false);
    NavigationService.navigateToReplacementUntil(Routes.loginScreen);
  }

  /// Leaves the welcome screen for sign up ("Create account").
  ///
  /// Sign up opens on top of login, the same stack the login screen's own
  /// "Sign up" link builds, so Back from sign up lands on login.
  void _createAccount(BuildContext context) {
    _logIn(context);
    NavigationService.navigateTo(Routes.signupScreen);
  }

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Scaffold(
      body: SafeArea(
        // Fills the screen on a phone, and scrolls instead of overflowing
        // when large accessibility text makes the copy taller than it.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 16.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Center(
                        child: SvgPicture.asset(
                          Theme.of(context).brightness == Brightness.light
                              ? Assets.icons.appLogoLight
                              : Assets.icons.appLogo,
                          height: 120.h,
                        ),
                      ),
                    ),
                    Text(
                      headline,
                      style: TextStyle(
                        fontSize: 30.sp,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: reacti.textPrimary,
                      ),
                    ),
                    SizedBox(height: 12.h),
                    Text(
                      explainer,
                      style: TextStyle(
                        fontSize: 16.sp,
                        height: 1.4,
                        color: reacti.textSecondary,
                      ),
                    ),
                    SizedBox(height: 32.h),
                    SizedBox(
                      height: 52.r,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: reacti.brandFill,
                          foregroundColor: reacti.onBrandFill,
                          shape: const StadiumBorder(),
                          textStyle: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed:
                            () =>
                                fromLogin
                                    ? _logIn(context)
                                    : _createAccount(context),
                        child: Text(fromLogin ? 'Got it' : 'Create account'),
                      ),
                    ),
                    // An explainer opened from login needs no second way out.
                    if (!fromLogin)
                      SizedBox(
                        height: 44.r,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: reacti.textPrimary,
                            textStyle: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () => _logIn(context),
                          child: const Text('I already have an account'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
