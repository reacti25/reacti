<?php

return [
    /*
    |--------------------------------------------------------------------------
    | Minimum age
    |--------------------------------------------------------------------------
    |
    | The youngest age that may hold a Reacti account, in years. Enforced
    | server-side on registration (UserRegisterRequest) — the client's date
    | picker is UX, not the control.
    |
    | 16 is a deliberate single worldwide rule (Achia, 2026-08-14): it clears
    | the GDPR-K ceiling so there is no per-country branching, and it fits an
    | app whose core flow records the viewer's face when they open a message.
    |
    | Changing this number changes who can register, so change it here — never
    | inline the value at a call site.
    |
    */
    'min_age' => (int) env('REACTI_MIN_AGE', 16),

    /*
    |--------------------------------------------------------------------------
    | Accounts per phone
    |--------------------------------------------------------------------------
    |
    | How many accounts one phone may create in 30 days (AuthService). The
    | sign-up code goes to an email address, and those are free to make, so
    | this is what stops one person from opening many accounts. 0 turns the
    | limit off (the testing lab does, since it signs up over and over on one
    | emulator). App builds that send no phone id are not limited.
    |
    */
    'signup_limit_per_device' => (int) env('REACTI_SIGNUP_LIMIT_PER_DEVICE', 3),

    /*
    |--------------------------------------------------------------------------
    | Sign in with Google and Apple
    |--------------------------------------------------------------------------
    |
    | The app ids whose sign-in proof this server accepts, per provider, as a
    | comma separated list (SocialTokenVerifier). Google: the client ids of
    | the iPhone app, the Android app and the server. Apple: the app's bundle
    | id. A proof made for any other app is refused.
    |
    | An empty list switches that provider off: POST /api/social-login then
    | answers 404 for it. That is the server side on/off switch, so there is
    | no second setting to keep in step.
    |
    */
    'social_client_ids' => [
        'google' => array_values(array_filter(array_map('trim', explode(',', (string) env('GOOGLE_CLIENT_IDS', ''))))),
        'apple' => array_values(array_filter(array_map('trim', explode(',', (string) env('APPLE_CLIENT_IDS', ''))))),
    ],

    /*
    |--------------------------------------------------------------------------
    | Google Play link
    |--------------------------------------------------------------------------
    |
    | Where the invite page sends Android visitors. Unset (the default), the
    | page shows the App Store to everyone, exactly as before Android existed:
    | a Play button must not appear before there is a listing (or closed-test
    | opt-in page) for it to open. Set it when the Android app is installable
    | (Android plan, Step 10).
    |
    */
    'play_store_url' => env('REACTI_PLAY_STORE_URL'),

    /*
    |--------------------------------------------------------------------------
    | Update prompt
    |--------------------------------------------------------------------------
    |
    | The newest app version per platform, used when the admin settings leave
    | it empty (see AppVersionController); an older app offers to update when
    | it opens. Unset: no prompt. May name a build after a plus sign
    | ("1.8.3+1228"): staging builds all share one version, so the staging
    | app build writes its own version+build here after each upload
    | (ios-testflight.yml) and only phones behind that build are asked.
    |
    | update_url: where "Update" goes. The App Store page and the Play listing
    | by default; staging points iPhones at TestFlight instead.
    |
    */
    'latest_version' => [
        'ios' => env('REACTI_LATEST_IOS'),
        'android' => env('REACTI_LATEST_ANDROID'),
    ],
    'update_url' => [
        'ios' => env('REACTI_UPDATE_URL_IOS', 'https://apps.apple.com/app/id6755814897'),
        'android' => env('REACTI_UPDATE_URL_ANDROID', 'https://play.google.com/store/apps/details?id=com.reacti.app'),
    ],
];
