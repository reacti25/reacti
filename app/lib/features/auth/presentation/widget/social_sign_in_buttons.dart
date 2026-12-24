import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../constants/text_font_style.dart';
import '../../../../gen/assets.gen.dart';
import '../../../../helpers/all_routes.dart';
import '../../../../helpers/feature_flags.dart';
import '../../../../helpers/loading_helper.dart';
import '../../../../helpers/navigation_service.dart';
import '../../../../helpers/toast.dart';
import '../../../../helpers/ui_helpers.dart';
import '../../../../theme/app_theme.dart';
import '../../data/social_login.dart';
import '../../data/social_proof.dart';
import '../enter_new_account.dart';

/// "Continue with Apple" and "Continue with Google", for log in and sign up.
///
/// Both screens show the same buttons because one tap covers both cases: the
/// server knows whether the person already has an account. Draws nothing while
/// [Flags.socialSignin] is off.
class SocialSignInButtons extends StatefulWidget {
  /// Creates the buttons; tests pass their own [ask], [login] and
  /// [googleReady].
  const SocialSignInButtons({
    super.key,
    this.ask = askProvider,
    this.login = socialLogin,
    this.googleReady,
  });

  /// Opens the provider's sheet; null means the person closed it.
  final Future<SocialProof?> Function(SocialProvider provider) ask;

  /// Sends the proof to the server.
  final Future<SocialLoginResult> Function(SocialProof proof) login;

  /// Whether Google can work in this build; defaults to [googleConfigured].
  final bool? googleReady;

  @override
  State<SocialSignInButtons> createState() => _SocialSignInButtonsState();
}

/// Runs one sign-in at a time.
class _SocialSignInButtonsState extends State<SocialSignInButtons> {
  /// True while a sheet or a server call is open; the buttons are off then.
  bool _busy = false;

  /// The buttons this phone and this build can offer.
  ///
  /// Apple comes first and only on iPhones, where the App Store requires it
  /// next to any other company's sign-in.
  List<SocialProvider> get _providers => [
    if (defaultTargetPlatform == TargetPlatform.iOS) SocialProvider.apple,
    if (widget.googleReady ?? googleConfigured) SocialProvider.google,
  ];

  /// Runs the whole sign-in with [provider], from the sheet to the next screen.
  Future<void> _continueWith(SocialProvider provider) async {
    setState(() => _busy = true);
    try {
      final proof = await widget.ask(provider);
      // The person closed the sheet, or left the screen.
      if (proof == null || !mounted) return;
      final SocialLoginResult result =
          await widget.login(proof).waitingForSuccess();
      _goOn(proof, result);
    } catch (_) {
      ToastUtil.showErrorMessage(
        "Could not reach ${provider.label}. Please try again.",
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the screen that fits [result].
  void _goOn(SocialProof proof, SocialLoginResult result) {
    switch (result) {
      case SocialSignedIn(:final response)
          when response.data?.canPickUsername ?? false:
        enterNewAccount(response);
      case SocialSignedIn():
        NavigationService.navigateToReplacementUntil(Routes.navigationScreen);
      case SocialNeedsDetails(:final firstName, :final lastName):
        NavigationService.navigateToWithArgs(Routes.socialDetailsRoute, {
          'proof': proof,
          'firstName': firstName,
          'lastName': lastName,
        });
      case SocialLoginFailed(:final message):
        ToastUtil.showErrorMessage(message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final providers = _providers;
    if (!FeatureFlags.instance.isEnabled(Flags.socialSignin) ||
        providers.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final provider in providers)
          Padding(
            padding: EdgeInsets.only(bottom: 12.h),
            child: _ProviderButton(
              provider: provider,
              onPressed: _busy ? null : () => _continueWith(provider),
            ),
          ),
        const _OrLine(),
        UIHelper.verticalSpace(24.h),
      ],
    );
  }
}

/// One outlined "Continue with ..." button.
class _ProviderButton extends StatelessWidget {
  /// Creates the button; a null [onPressed] turns it off.
  const _ProviderButton({required this.provider, required this.onPressed});

  /// The company on the button.
  final SocialProvider provider;

  /// Called on tap.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = context.reacti.textPrimary;
    return OutlinedButton.icon(
      key: Key('continue-with-${provider.name}'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        foregroundColor: color,
        side: BorderSide(color: context.reacti.outline),
      ),
      icon: _logo(color),
      label: Text(
        "Continue with ${provider.label}",
        style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
          color: color,
        ),
      ),
    );
  }

  /// The company's mark. Apple's is one colour and follows the theme; Google's
  /// must keep its own four.
  Widget _logo(Color color) => switch (provider) {
    SocialProvider.apple => SvgPicture.asset(
      Assets.icons.appleLogo,
      height: 20,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    ),
    SocialProvider.google => SvgPicture.asset(
      Assets.icons.googleLogo,
      height: 20,
    ),
  };
}

/// The "or" between the buttons and the email form.
class _OrLine extends StatelessWidget {
  /// Creates the line.
  const _OrLine();

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Divider(color: context.reacti.hairline));
    return Row(
      spacing: 12.w,
      children: [
        line,
        Text(
          "or",
          style: TextFontStyle.headline12w400CDDDDDDPoppins.copyWith(
            color: context.reacti.textSecondary,
          ),
        ),
        line,
      ],
    );
  }
}
