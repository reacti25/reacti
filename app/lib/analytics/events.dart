// ignore_for_file: constant_identifier_names

/// Typed analytics event names and property keys, plus the **allowlist** that
/// the [AnalyticsService] enforces.
///
/// This is the code mirror of `docs/analytics/event-catalog.md`: every event and
/// every allowed property is a constant here, and [eventAllowlist] maps each
/// event to the feature properties it may carry. Feature code uses these
/// constants — never raw strings — so events stay consistent and the privacy
/// allowlist is enforceable.
///
/// To add an event: update the catalog doc and these constants together in the
/// same PR. The analytics tests fail the build if the two drift (an event with
/// no allowlist entry, or an allowlist key that is not a known [Props]).
library;

/// Canonical event names (the wire value sent to the analytics backend).
final class Events {
  Events._();

  // App lifecycle
  static const String appOpen = 'app_open';
  static const String screenView = 'screen_view';
  static const String sessionStart = 'session_start';

  // UI performance (timing metadata only)
  static const String screenRender = 'screen_render';
  static const String frameJank = 'frame_jank';

  // Messaging
  static const String messageSent = 'message_sent';
  static const String mediaUploaded = 'media_uploaded';

  /// On-send media compression (downscale/re-encode) that runs on the sender's
  /// device *before* the upload. Its cost is otherwise invisible — `send_ms` /
  /// `upload_ms` only cover the HTTP call — so it's the missing piece when the
  /// sender feels a delay between hitting send and the upload starting.
  static const String mediaCompressed = 'media_compressed';
  static const String messageReceived = 'message_received';

  // Reaction / patent flow (metadata only — never the recorded media)
  static const String reactionRecorded = 'reaction_recorded';
  static const String reactionSent = 'reaction_sent';
  static const String reactionViewed = 'reaction_viewed';

  /// The viewer opened "Watch together" on a reaction (metadata only).
  static const String watchTogetherOpened = 'watch_together_opened';

  /// The clip of a media beside its reaction was made, or could not be
  /// (metadata only: how long it took and why it failed, never the clip).
  static const String clipMade = 'clip_made';

  /// A clip went out: into a Reacti chat, the phone's share list, or Photos.
  static const String clipShared = 'clip_shared';

  // One-time ("view once") media: the three steps the apps see. The server
  // closes the funnel with its own `one_time_erased`.
  static const String oneTimeSent = 'one_time_sent';
  static const String oneTimeOpened = 'one_time_opened';
  static const String oneTimeReactionWatched = 'one_time_reaction_watched';

  /// The viewer took a screenshot of one-time media (iPhone; Android blocks it).
  static const String oneTimeScreenshot = 'one_time_screenshot';

  /// The loop closing for the first time: a reaction came back to something
  /// this user sent. The real aha — a Reacti is not a Reacti until a face
  /// returns — and so the truest activation marker in the app.
  static const String firstReactionReceived = 'first_reaction_received';
  static const String markViewedToReaction = 'mark_viewed_to_reaction';

  /// Outcome of the `mark-viewed` call that gates the reaction flow — emitted
  /// from the view-inbox/view-group rx layer so a failed mark-viewed (which
  /// silently aborts the flow) is observable.
  static const String markViewedResult = 'mark_viewed_result';

  /// The reaction send was skipped at an early-return (missing user/group/
  /// message id) after the media was opened — a wiring fault that would
  /// otherwise leave a viewed message with no reaction and no signal.
  static const String reactionSendSkipped = 'reaction_send_skipped';

  // Patent authenticity / media UX (timing metadata only — never the media)
  static const String mediaLoaded = 'media_loaded';
  static const String mediaExposure = 'media_exposure';
  static const String recordingMediaOverlap = 'recording_media_overlap';

  /// Per-segment timing of the open sequence (tap → mark-viewed → media-ready →
  /// painted → record-start), anchored at the tap (t=0). The Phase-0 baseline
  /// that proves the trigger-on-paint re-anchoring (see
  /// `docs/PLAN-media-timing-and-speed-2026-06-23.md`).
  static const String mediaTimeline = 'media_timeline';

  /// Seal integrity: did a received media message arrive sealed (blurred) or
  /// already-open? The core-feature KPI and the diagnostic for the
  /// "media arrives unsealed" investigation (Branch C).
  static const String mediaReceivedSealState = 'media_received_seal_state';

  // Growth & funnel
  static const String registerStarted = 'register_started';
  static const String otpVerified = 'otp_verified';

  /// A new account was created (OTP verified). The activation funnel's first
  /// step and the anchor for the north-star "first reaction within 24h" cohort.
  static const String signupCompleted = 'signup_completed';

  /// The new user left the "Your @name" screen. `changed` says whether they
  /// typed their own name or kept the suggested one.
  static const String signupUsernamePicked = 'signup_username_picked';

  /// The sign-up form refused to send. `reason` names the rule that stopped
  /// it (never the typed value), so we can see where people give up.
  static const String signupFormBlocked = 'signup_form_blocked';
  static const String firstMessageSent = 'first_message_sent';
  static const String consentDecision = 'consent_decision';

  // Engagement & social graph
  static const String groupCreated = 'group_created';
  static const String groupJoined = 'group_joined';
  static const String friendAdded = 'friend_added';

  // --- Invite loop (Feature 5) ---
  /// A contact was invited via the share sheet (share sheet was invoked).
  static const String inviteShared = 'invite_shared';

  /// The post-signup "Connect with {Inviter}" screen was shown.
  static const String inviteOpened = 'invite_opened';

  /// The invitee tapped Connect and the friendship was created.
  static const String inviteConnected = 'invite_connected';

  /// Looking up a tapped invite failed twice (the first try and its one
  /// retry), so the person saw "Couldn't open this invite". Not sent when the
  /// server answered that the invite does not exist.
  static const String inviteLookupFailed = 'invite_lookup_failed';

  // --- Onboarding / activation (demo Reacti) ---
  /// The one-time practice Reacti was started (Step 1 CTA tapped).
  /// A walkthrough step was shown. `step` says which.
  ///
  /// The walkthrough has been built and rebuilt for weeks on judgement alone.
  /// One event per step is the standard onboarding shape, and the only way to
  /// see which step loses people rather than guessing.
  static const String walkthroughStepShown = 'walkthrough_step_shown';

  /// The walkthrough was replayed deliberately from Profile.
  ///
  /// Distinguishes "shown to a new user" from "asked for again", which are
  /// different behaviours that would otherwise sit in one number.
  static const String walkthroughReplayed = 'walkthrough_replayed';

  /// The demo screen was opened.
  ///
  /// Distinct from [demoStarted], which is the user tapping "Open demo
  /// Reacti". Without this, anyone who opens the demo and backs out is
  /// invisible, and that gap is exactly where a demo would be losing people.
  static const String demoOpened = 'demo_opened';

  static const String demoStarted = 'demo_started';

  /// The practice Reacti reached its reveal (Step 3) — the activation funnel's
  /// "Demo done" step. Never carries the captured media.
  static const String demoReactionCompleted = 'demo_reaction_completed';

  // --- OS permission dialogs ---
  /// An OS permission dialog returned an answer. `permission` says which one,
  /// `result` says what the user chose.
  ///
  /// The camera answer is the load-bearing one: a denial kills the whole point
  /// of the app for that person, and without this they are indistinguishable
  /// from someone who simply never sent a reaction.
  static const String permissionResult = 'permission_result';

  // --- Notifications ---
  /// A push was tapped and opened the app. `push_kind` says which kind
  /// (messages, groups, reactions, friend_requests), so open rates can be
  /// read per kind against what the server sent.
  static const String pushOpened = 'push_opened';

  /// The "Want to know when their reaction is back?" question was answered.
  /// `decision` is `yes` or `not_now`.
  static const String pushPrimerAnswered = 'push_primer_answered';

  /// A switch on the Notifications page was flipped (`setting`, `enabled`).
  static const String notificationSettingChanged =
      'notification_setting_changed';

  // --- Returning users ---
  /// A sign-in attempt finished. `result` is success or failure.
  ///
  /// [registerStarted] onward covers new accounts only, so a returning user
  /// stuck at the login screen was previously invisible.
  static const String loginResult = 'login_result';

  // --- Leaving (the "why" behind a retention drop) ---
  /// A friendship was removed by this user.
  static const String friendRemoved = 'friend_removed';

  /// This user left a group.
  static const String groupLeft = 'group_left';

  /// This user deleted their account. The strongest churn signal there is.
  static const String accountDeleted = 'account_deleted';

  /// The app was backgrounded, closing a session opened by [sessionStart].
  /// Carries `elapsed_ms`, which is the only source of session length.
  static const String sessionEnd = 'session_end';

  /// Every known event name — used by tests to assert allowlist completeness.
  static const Set<String> all = {
    appOpen,
    screenView,
    sessionStart,
    screenRender,
    frameJank,
    messageSent,
    mediaUploaded,
    mediaCompressed,
    messageReceived,
    reactionRecorded,
    reactionSent,
    reactionViewed,
    watchTogetherOpened,
    clipMade,
    clipShared,
    oneTimeSent,
    oneTimeOpened,
    oneTimeReactionWatched,
    oneTimeScreenshot,
    firstReactionReceived,
    markViewedToReaction,
    markViewedResult,
    reactionSendSkipped,
    mediaLoaded,
    mediaExposure,
    recordingMediaOverlap,
    mediaTimeline,
    mediaReceivedSealState,
    registerStarted,
    otpVerified,
    signupCompleted,
    signupUsernamePicked,
    signupFormBlocked,
    firstMessageSent,
    consentDecision,
    groupCreated,
    groupJoined,
    friendAdded,
    walkthroughStepShown,
    walkthroughReplayed,
    demoOpened,
    demoStarted,
    demoReactionCompleted,
    inviteShared,
    inviteOpened,
    inviteConnected,
    inviteLookupFailed,
    permissionResult,
    pushOpened,
    pushPrimerAnswered,
    notificationSettingChanged,
    loginResult,
    friendRemoved,
    groupLeft,
    accountDeleted,
    sessionEnd,
  };
}

/// Canonical property keys (allowlisted metadata only — never content/PII).
final class Props {
  Props._();

  // --- Global properties (attached to every event by the service) ---
  static const String distinctId = 'distinct_id';
  static const String analyticsEnv = 'analytics_env';
  static const String platform = 'platform';
  static const String appVersion = 'app_version';
  static const String appBuild = 'app_build';
  static const String sessionId = 'session_id';
  static const String ts = 'ts';

  // --- Per-event feature properties ---
  static const String messageType = 'message_type';
  static const String scope = 'scope';
  static const String sendMs = 'send_ms';
  static const String result = 'result';
  static const String hasReply = 'has_reply';
  static const String uploadMs = 'upload_ms';

  /// Milliseconds the on-send compression took on the sender's device (image
  /// downscale or video transcode) before the upload began.
  static const String compressMs = 'compress_ms';
  static const String sizeBucket = 'size_bucket';
  static const String network = 'network';
  static const String mediaKind = 'media_kind';

  /// Who is watching a pair: `sender` (of the media) or `reactor`.
  static const String viewerRole = 'viewer_role';

  /// Whether the reaction carried its measured `media_offset_ms`.
  static const String exactTiming = 'exact_timing';

  /// Where a clip went: `reacti`, `system` (the phone's share list) or `save`.
  static const String shareTarget = 'share_target';

  /// Whether a clip shared to another app carried the invite line.
  static const String inviteLine = 'invite_line';

  /// Which app the phone's share list handed the clip to, as iPhone names
  /// it (an app identifier, never a person or a chat).
  static const String shareApp = 'share_app';
  static const String deliveryMs = 'delivery_ms';
  static const String coldStartMs = 'cold_start_ms';
  static const String isColdStart = 'is_cold_start';

  /// How long each awaited start-up step took, in milliseconds, so a slow
  /// `cold_start_ms` says which step it was. The first three run side by side,
  /// so their times overlap; the longest one is the wait.
  static const String firebaseInitMs = 'firebase_init_ms';
  static const String storageInitMs = 'storage_init_ms';
  static const String tokenLoadMs = 'token_load_ms';
  static const String analyticsInitMs = 'analytics_init_ms';
  static const String crashReporterInitMs = 'crash_reporter_init_ms';
  static const String screen = 'screen';
  static const String previousScreen = 'previous_screen';
  static const String recordMs = 'record_ms';

  /// How long the camera took from being asked to record to actually
  /// recording (ms). With the camera switched on at the tap this is the
  /// recording start alone; the time the viewer looks at the media unfilmed.
  static const String recordStartDelayMs = 'record_start_delay_ms';
  static const String failureReason = 'failure_reason';

  /// What started the silent recording: `painted` / `timeout` (paint-anchored
  /// trigger) or `immediate` (flag off). Splits overlap by trigger on the
  /// dashboard and surfaces the timeout share.
  static const String recordTriggerReason = 'record_trigger_reason';

  /// Why a reaction send was skipped: `missing_user_id` | `missing_group_id` |
  /// `null_message_id` | `in_call` | `no_camera_access` (the last two keep the
  /// media sealed). On `signup_form_blocked`: the rule that stopped the form,
  /// `first_name_missing` | `last_name_short` | `email_missing` |
  /// `email_invalid` | `dob_missing` | `under_age` | `password_missing` |
  /// `password_short` | `terms`. On `invite_lookup_failed`: the kind of
  /// failure, a Dio error type name (`connectionError`, `badResponse`,
  /// `cancel`, ...) or `badBody` for an answer that could not be read.
  static const String reason = 'reason';

  /// The HTTP status the server answered with on a failed request, e.g. `503`.
  /// Absent when no answer came back at all.
  static const String httpStatus = 'http_status';
  static const String elapsedMs = 'elapsed_ms';

  /// How something was done. Sign-in and sign-up: `google` | `apple`, absent
  /// for email. Adding a friend: `accept_request` | `has_friend` | `invite`.
  static const String method = 'method';
  static const String decision = 'decision';
  static const String memberCountBucket = 'member_count_bucket';
  static const String groupSizeBucket = 'group_size_bucket';

  // --- Patent authenticity / media UX timing (ms; metadata only) ---
  /// Unblur → media first painted/decoded (image decode or video first frame).
  static const String mediaLoadMs = 'media_load_ms';

  /// How long the viewed media was actually on screen (unblur → hidden).
  static const String mediaExposureMs = 'media_exposure_ms';

  /// Milliseconds the silent recording window overlapped the media-exposure
  /// window — the authenticity signal (reaction captured while media was shown).
  static const String overlapMs = 'overlap_ms';

  /// [overlapMs] as a percentage of [recordingDurationMs] (0–100, clamped).
  static const String overlapPct = 'overlap_pct';

  /// Signed offset of recording start relative to media becoming visible
  /// (negative = recording began before the media was on screen).
  static const String recordingStartOffsetMs = 'recording_start_offset_ms';

  /// Duration of the silent recording window.
  static const String recordingDurationMs = 'recording_duration_ms';

  // --- Tap-anchored open timeline (ms from tap; null until that segment
  // occurs). The baseline for the trigger-on-paint re-anchoring (Phase 1). ---
  /// tap → `mark-viewed` response (unblur).
  static const String markViewedMs = 'mark_viewed_ms';

  /// tap → media ready (image decoded / video first frame).
  static const String mediaReadyMs = 'media_ready_ms';

  /// tap → first painted frame after the media was ready (the moment the
  /// trigger re-anchor will fire on).
  static const String paintedMs = 'painted_ms';

  /// tap → silent recording start.
  static const String recordStartMs = 'record_start_ms';

  // --- UI performance ---
  /// Route push → first painted frame of the new screen (time-to-interactive).
  static const String screenRenderMs = 'screen_render_ms';

  /// Milliseconds from this install's FIRST LAUNCH to the event.
  ///
  /// Time-to-value, per funnel step. Absent when the install predates the
  /// first-launch stamp, rather than zero, which would read as an instant
  /// conversion that never happened.
  static const String msSinceFirstLaunch = 'ms_since_first_launch';

  /// Coarse country, from the device locale (e.g. `IL`, `US`).
  ///
  /// Region only, never a city and never coordinates. Enough to answer "where
  /// are our users" without narrowing anyone down.
  static const String country = 'country';

  /// Device language (e.g. `en`, `he`), for deciding what to translate.
  static const String language = 'language';

  /// Which walkthrough step an event refers to, e.g. `add_friend`.
  ///
  /// The step name, not an index: renumbering the walkthrough must not silently
  /// re-label months of history.
  static const String step = 'step';

  /// Number of janky frames (over the budget) in the reported window.
  static const String jankFrameCount = 'jank_frame_count';

  /// Arrival seal state of a received media message: `sealed` (would render the
  /// blur placeholder) | `open` (rendered unblurred — a bug when it shouldn't).
  static const String sealState = 'seal_state';

  /// Raw `media_type` string exactly as received from the API/broadcast (e.g.
  /// `image`, `video`, `image/jpeg`, or `(null)` when absent). Diagnostic only —
  /// reveals unexpected values that slip past the exact-string seal condition.
  static const String mediaTypeRaw = 'media_type_raw';

  /// Slowest single frame (ms) in the reported window.
  static const String jankMaxMs = 'jank_max_ms';

  /// Total frames observed in the reported window (denominator for jank rate).
  static const String frameCount = 'frame_count';

  /// Refresh rate (Hz) of the screen the window ran on: 60, 90, 120. One
  /// refresh interval is the budget a frame's build and raster are judged by.
  static const String refreshHz = 'refresh_hz';

  /// Frames in the window whose build (Dart code) alone took longer than one
  /// refresh interval.
  static const String slowBuildCount = 'slow_build_count';

  /// Frames in the window whose raster (drawing) alone took longer than one
  /// refresh interval.
  static const String slowRasterCount = 'slow_raster_count';

  /// Longest build of a single frame (ms) in the reported window.
  static const String buildMaxMs = 'build_max_ms';

  /// Longest raster of a single frame (ms) in the reported window.
  static const String rasterMaxMs = 'raster_max_ms';

  /// Frames of the smooth windows that emitted nothing since the previous
  /// `frame_jank` event. `frame_count + quiet_frame_count` is every frame
  /// drawn, the honest denominator for a slow-frame percentage.
  static const String quietFrameCount = 'quiet_frame_count';

  /// Dart type name of the error behind a failed send, e.g. `SocketException`.
  /// A class name from the code, never a message or a path. Splits the
  /// `failure_reason` value `unknown` into something that can be acted on.
  static const String errorType = 'error_type';

  /// Which OS permission an event refers to: `camera` | `microphone` |
  /// `notifications` | `contacts`.
  ///
  /// The name, not a platform enum value: the two platforms spell these
  /// differently and a dashboard should not have to know that.
  static const String permission = 'permission';

  /// Which kind of push an event refers to: `messages` | `groups` |
  /// `reactions` | `friend_requests`, or `unknown` from an older server.
  static const String pushKind = 'push_kind';

  /// Which Notifications page switch: `messages` | `groups` | `reactions` |
  /// `friend_requests` | `preview`.
  static const String setting = 'setting';

  /// Whether a switch was turned on (true) or off (false).
  static const String enabled = 'enabled';

  /// Whether the new user typed their own @name (true) or kept the suggested
  /// one (false).
  static const String changed = 'changed';

  /// The seven global property keys, always allowed on every event.
  static const Set<String> globals = {
    distinctId,
    analyticsEnv,
    platform,
    appVersion,
    appBuild,
    sessionId,
    ts,
    country,
    language,
  };
}

/// Per-event allowlist of **feature** property keys (globals are always allowed
/// and are added separately by the service). Any property a caller passes that
/// is not in this set for the given event is dropped before dispatch.
///
/// This map is the enforcement of `docs/analytics/event-catalog.md`. Events with
/// no feature props map to an empty set (globals only).
const Map<String, Set<String>> eventAllowlist = {
  Events.appOpen: {
    Props.coldStartMs,
    Props.isColdStart,
    Props.firebaseInitMs,
    Props.storageInitMs,
    Props.tokenLoadMs,
    Props.analyticsInitMs,
    Props.crashReporterInitMs,
  },
  Events.screenView: {Props.screen, Props.previousScreen},
  Events.sessionStart: {},
  Events.screenRender: {Props.screen, Props.screenRenderMs},
  Events.frameJank: {
    Props.screen,
    Props.jankFrameCount,
    Props.jankMaxMs,
    Props.frameCount,
    Props.refreshHz,
    Props.slowBuildCount,
    Props.slowRasterCount,
    Props.buildMaxMs,
    Props.rasterMaxMs,
    Props.quietFrameCount,
  },
  Events.messageSent: {
    Props.messageType,
    Props.scope,
    Props.sendMs,
    Props.result,
    Props.hasReply,
    Props.failureReason,
    Props.errorType,
  },
  Events.mediaUploaded: {
    Props.uploadMs,
    Props.sizeBucket,
    Props.network,
    Props.mediaKind,
    Props.result,
  },
  Events.mediaCompressed: {
    Props.compressMs,
    Props.mediaKind,
    Props.sizeBucket,
    Props.result,
  },
  Events.messageReceived: {Props.messageType, Props.scope, Props.deliveryMs},
  Events.reactionRecorded: {
    Props.scope,
    Props.recordMs,
    Props.recordStartDelayMs,
    Props.recordTriggerReason,
    Props.result,
    Props.failureReason,
  },
  Events.reactionSent: {
    Props.scope,
    Props.uploadMs,
    Props.sizeBucket,
    Props.result,
    Props.failureReason,
    Props.errorType,
  },
  Events.reactionViewed: {Props.scope},
  Events.oneTimeSent: {Props.scope},
  Events.oneTimeOpened: {Props.scope},
  Events.oneTimeReactionWatched: {Props.scope},
  Events.oneTimeScreenshot: {Props.scope},
  Events.markViewedToReaction: {Props.scope, Props.elapsedMs},
  Events.markViewedResult: {Props.scope, Props.result, Props.failureReason},
  Events.reactionSendSkipped: {Props.scope, Props.reason},
  Events.mediaLoaded: {
    Props.scope,
    Props.mediaKind,
    Props.network,
    Props.mediaLoadMs,
    Props.result,
  },
  Events.mediaExposure: {Props.scope, Props.mediaKind, Props.mediaExposureMs},
  Events.watchTogetherOpened: {
    Props.scope,
    Props.mediaKind,
    Props.viewerRole,
    Props.exactTiming,
  },
  Events.clipMade: {
    Props.scope,
    Props.mediaKind,
    Props.elapsedMs,
    Props.result,
    Props.failureReason,
  },
  Events.clipShared: {
    Props.scope,
    Props.shareTarget,
    Props.inviteLine,
    Props.shareApp,
  },
  Events.mediaTimeline: {
    Props.scope,
    Props.mediaKind,
    Props.network,
    Props.markViewedMs,
    Props.mediaReadyMs,
    Props.paintedMs,
    Props.recordStartMs,
  },
  Events.mediaReceivedSealState: {
    Props.sealState,
    Props.mediaKind,
    Props.scope,
    Props.mediaTypeRaw,
  },
  Events.recordingMediaOverlap: {
    Props.scope,
    Props.mediaKind,
    Props.network,
    Props.overlapMs,
    Props.overlapPct,
    Props.recordingStartOffsetMs,
    Props.recordingDurationMs,
    Props.mediaExposureMs,
  },
  // The activation funnel. Each step carries how long it took from this
  // install's first launch, which is what makes time-to-value answerable at
  // all; it is per-step rather than global because only these events are
  // measured against that clock.
  Events.registerStarted: {Props.method, Props.msSinceFirstLaunch},
  Events.otpVerified: {Props.result, Props.msSinceFirstLaunch},
  Events.signupCompleted: {Props.method, Props.msSinceFirstLaunch},
  Events.signupUsernamePicked: {Props.changed},
  Events.signupFormBlocked: {Props.reason},
  Events.firstMessageSent: {
    Props.scope,
    Props.messageType,
    Props.msSinceFirstLaunch,
  },
  Events.firstReactionReceived: {Props.msSinceFirstLaunch},
  Events.consentDecision: {Props.decision},
  Events.groupCreated: {Props.memberCountBucket, Props.msSinceFirstLaunch},
  Events.groupJoined: {Props.groupSizeBucket},
  Events.friendAdded: {Props.method, Props.msSinceFirstLaunch},
  // Onboarding walkthrough: which step, and whether it was asked for again.
  // No content, only the step's name.
  Events.walkthroughStepShown: {Props.step, Props.msSinceFirstLaunch},
  Events.walkthroughReplayed: {},
  // Demo Reacti: metadata-free by design — never reference the captured media.
  Events.demoOpened: {Props.msSinceFirstLaunch},
  Events.demoStarted: {},
  Events.demoReactionCompleted: {},
  // Invite loop: metadata-free (never the contact, code, or any PII).
  Events.inviteShared: {},
  Events.inviteOpened: {},
  Events.inviteConnected: {},
  // The kind of failure only, still never the code or the address.
  Events.inviteLookupFailed: {Props.reason, Props.errorType, Props.httpStatus},
  // OS permission dialogs. `permission` + `result` only - never which contact,
  // never what was captured once permission was given.
  Events.permissionResult: {
    Props.permission,
    Props.result,
    Props.msSinceFirstLaunch,
  },
  // Notifications: only the kind or switch, never who sent what.
  Events.pushOpened: {Props.pushKind},
  Events.pushPrimerAnswered: {Props.decision, Props.msSinceFirstLaunch},
  Events.notificationSettingChanged: {Props.setting, Props.enabled},
  // Sign-in. Never the email, never the reason text - only the coarse enum.
  Events.loginResult: {Props.method, Props.result, Props.failureReason},
  // Leaving. Deliberately property-free: who was removed, or which group, is
  // nobody's business and would not change what the number is read for.
  Events.friendRemoved: {},
  Events.groupLeft: {},
  Events.accountDeleted: {},
  Events.sessionEnd: {Props.elapsedMs},
};
