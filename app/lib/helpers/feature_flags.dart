import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../analytics/analytics_config.dart';

/// Registered feature-flag keys — the wire names used both in PostHog and in
/// the `--dart-define=flag.<key>=true|false` build override.
///
/// This is the **single place new flags are declared**. Add the key here, its
/// safe default in [FeatureFlags.defaults], and its compile-time override in
/// [FeatureFlags.overrides] (the override needs a const literal name).
class Flags {
  Flags._();

  /// Phase-1 re-anchor of the silent-recording trigger to the first painted
  /// frame. **Off by default** until proven on the overlap dashboard.
  static const String reactionTriggerOnPaint = 'reaction_trigger_on_paint';

  /// Phase-3 (3.3) route Dio through the native iOS HTTP stack (NSURLSession via
  /// `cupertino_http`) for HTTP/3 + connection migration. **Off by default** —
  /// this is the remote kill-switch for the change that carries the patented
  /// multipart reaction upload, so it can be flipped off without an App Store
  /// release. Resolved at client-build time; a flip takes effect next launch.
  static const String nativeHttp = 'native_http';

  /// Offers the "One-time" switch when attaching media in a 1:1 chat.
  ///
  /// Gates SENDING only; a one-timer that arrives is always honoured. Off by
  /// default because the app is released before the server: until the server
  /// that understands a one-time send is live, it would store the photo as
  /// ordinary, permanent media. Turn it on per environment once that server
  /// is deployed there.
  static const String oneTimeMedia = 'one_time_media';

  /// Shows "Watch together" on a reaction: the media and the reaction to it
  /// played side by side, in step. **Off by default** until Achia has
  /// confirmed it on staging and the privacy policy that explains sharing is
  /// live (plan docs/PLAN-watch-together-2026-12-10.md, decision 6).
  static const String watchTogether = 'watch_together';

  /// Frames every reaction around its face: the circle in a chat, Watch
  /// together and the shared clip show the face, moved in on when it is
  /// small and followed when it moves. **Off by default** until Achia has
  /// confirmed it on staging (plan docs/PLAN-face-framing-2026-12-12.md).
  static const String faceFraming = 'face_framing';

  /// Shows the Google and Apple buttons on the login and sign-up screens.
  /// **Off by default** until Achia has confirmed them on staging (plan
  /// docs/PLAN-signup-google-username-2026-12-23.md, Step 2).
  static const String socialSignin = 'social_signin';
}

/// A remote source of feature-flag values, cached for synchronous reads.
///
/// PostHog's SDK resolves flags asynchronously, but the patent trigger needs a
/// flag decision synchronously at tap time — so values are pre-fetched into a
/// cache ([reload]) and read synchronously ([cached]).
abstract interface class FlagSource {
  /// Cached value for [key], or null when unknown/unavailable so the resolver
  /// falls through to the safe default.
  bool? cached(String key);

  /// Refreshes the cache for [keys]. Fail-safe — never throws.
  Future<void> reload(Iterable<String> keys);
}

/// Resolves a feature flag with fixed precedence:
///
/// 1. **compile-time** `--dart-define=flag.<key>=true|false` override
///    (deterministic per build — wins when set),
/// 2. **remote** PostHog flag (cached at startup),
/// 3. **safe default** from [defaults] (flag absent everywhere → default;
///    in-progress work is registered off).
///
/// Reads are synchronous; [load] pre-fetches the remote values once at startup.
/// With no analytics keys (plain/prod build, all tests) the remote source is
/// inert and every flag resolves to its default — current behaviour unchanged.
class FeatureFlags {
  FeatureFlags._(this._source);

  /// Process-wide instance backed by PostHog.
  static FeatureFlags _instance = FeatureFlags._(PostHogFlagSource());

  /// The shared resolver. Reads are synchronous and safe on the patent path.
  static FeatureFlags get instance => _instance;

  /// Test seam: swap the shared instance (e.g. over a fake [FlagSource]) to
  /// exercise flag-on behaviour; pair with [debugResetInstance] in tearDown.
  @visibleForTesting
  static set debugInstance(FeatureFlags value) => _instance = value;

  /// Restores the default PostHog-backed instance after a test override.
  @visibleForTesting
  static void debugResetInstance() =>
      _instance = FeatureFlags._(PostHogFlagSource());

  /// Test seam: build an instance over a fake [FlagSource].
  @visibleForTesting
  FeatureFlags.withSource(this._source);

  final FlagSource _source;

  /// Whether [key] is enabled, applying the precedence above. Synchronous and
  /// safe to call on the load-bearing patent path.
  bool isEnabled(String key) => resolve(
    override: overrides[key],
    remote: _source.cached(key),
    fallback: defaults[key] ?? false,
  );

  /// Pre-fetches remote values for every registered flag. Fire-and-forget at
  /// startup; until it completes (or if it fails) flags resolve to their
  /// override/default, so the safe path is never blocked.
  Future<void> load() => _source.reload(defaults.keys);

  /// Pure precedence resolver (override > remote > fallback). A non-empty
  /// [override] is read as a boolean string (`true`/`1` → true, else false);
  /// a null/empty override falls through to [remote], then [fallback].
  static bool resolve({
    String? override,
    bool? remote,
    required bool fallback,
  }) {
    if (override != null && override.isNotEmpty) {
      return override == 'true' || override == '1';
    }
    if (remote != null) return remote;
    return fallback;
  }

  /// Safe defaults — the registry of known flags. Everything in-progress is off.
  static const Map<String, bool> defaults = {
    Flags.reactionTriggerOnPaint: false,
    Flags.nativeHttp: false,
    Flags.oneTimeMedia: false,
    Flags.watchTogether: false,
    Flags.faceFraming: false,
    Flags.socialSignin: false,
  };

  /// Compile-time overrides, read as const because [String.fromEnvironment]
  /// requires a literal name. An empty string means "no override for this flag"
  /// (the common case — overrides are only set on a specific staging build).
  static const Map<String, String> overrides = {
    Flags.reactionTriggerOnPaint: String.fromEnvironment(
      'flag.reaction_trigger_on_paint',
    ),
    Flags.nativeHttp: String.fromEnvironment('flag.native_http'),
    Flags.oneTimeMedia: String.fromEnvironment('flag.one_time_media'),
    Flags.watchTogether: String.fromEnvironment('flag.watch_together'),
    Flags.faceFraming: String.fromEnvironment('flag.face_framing'),
    Flags.socialSignin: String.fromEnvironment('flag.social_signin'),
  };
}

/// [FlagSource] backed by PostHog's cached feature flags.
class PostHogFlagSource implements FlagSource {
  final Map<String, bool> _cache = {};

  @override
  bool? cached(String key) => _cache[key];

  @override
  Future<void> reload(Iterable<String> keys) async {
    // No analytics keys → no SDK; leave the cache empty so flags use defaults.
    if (!AnalyticsConfig.analyticsEnabled) return;
    try {
      await Posthog().reloadFeatureFlags();
      for (final key in keys) {
        _cache[key] = await Posthog().isFeatureEnabled(key);
      }
    } catch (_) {
      // Flag service unavailable → keep whatever is cached; resolver falls back.
    }
  }
}
