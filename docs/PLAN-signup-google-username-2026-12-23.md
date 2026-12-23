# Plan: faster sign-up, your own @name, Google and Apple

**Status: build approved by Achia on 2026-12-24. Step 1 is being built on the branch `feat/signup-short-form-username`. Merging into develop, a staging build and anything on production each still need Achia's yes.**
Written 2026-12-23. Code facts are from `origin/develop` at `1e77fde`.

## 1. Why, and what the numbers really say

Sign-up today: 7 fields + terms tick + a 4-digit email code. The @name is
built from first + last name; changing it is hidden in Edit Profile.

PostHog, production only, last 90 days, by device:

| | Saw the form | Sent it | Passed the code | Account made |
|---|---|---|---|---|
| Android | 23 | 11 | 10 | 10 |
| iPhone | 6 (only new builds report this) | 7 | 7 | 7 |

* The email code loses almost nobody. **The loss is on the form, on Android.**
* Honest limit: Android production is still the Play closed test. Some of
  those 23 are testers who open the app and leave. So the numbers say "likely",
  not "proven". The fix is cheap either way, and Android is where new users
  arrive once Play production opens.

## 2. Decisions

| Topic | Choice | Who decided |
|---|---|---|
| @name at sign-up | Suggested name filled in, live "free / taken" check, one tap keeps it | Achia, 12-23 |
| Code by SMS | No. The code stays by email only until the move to AWS. | Achia, 12-23 |
| Birthday | Asked on every path, Google and Apple too. Hard stop under 16. | Locked (age gate) |
| Fields on the form | Remove Phone and Confirm password (7 fields become 5) | Recommended |
| One person, one account | Email code + Google / Apple + a limit of 3 new accounts per phone | Recommended |
| Order | Step 1 our own code, Step 2 Google + Apple | Recommended |

## 3. Sign-up after the change

**Email path**

1. One form: first name, last name (optional), email, birthday, password (an
   eye icon replaces typing it twice), terms tick.
2. Email code, as today.
3. New screen "Your @name": the suggestion is filled in. Continue keeps it, or
   type another and see at once if it is free.

The account already exists before screen 3. Someone who closes the app there
still has an account with the suggested name, so the new screen cannot lose a
sign-up.

**Google / Apple path** (Step 2)

1. Tap "Continue with Google" (iPhone also shows "Continue with Apple").
2. One screen: birthday + @name (filled in) + terms tick.
3. In. No password, no email code: Google / Apple already checked the email.

**Phone number**: no longer asked at sign-up. Today it is optional and nobody
checks it, so it proves nothing. It becomes a one-line prompt on the Contacts
screen ("Add your number so friends who have it can find you"). Edit Profile
already has the field.

## 4. One person, one account (without SMS)

No app fully stops this. WhatsApp is one account per SIM, and a second SIM is
a second account. The aim: a second account costs real effort.

| Tool | Strength | When |
|---|---|---|
| Email code | Weak alone: one person has many emails | Today, stays |
| Limit: 3 new accounts per phone in 30 days | Medium: one phone cannot mass-produce accounts | Step 1 |
| Google / Apple account | Medium: checked email, hard to mass-produce | Step 2 |
| Same email = same account | No duplicate when someone uses Google and email | Step 2 |
| SMS code | Strongest practical | After AWS (Achia's decision) |

The limit in plain words: the app sends the phone's id with the sign-up, the
server refuses a 4th new account from that phone inside 30 days. Deleting an
account frees its place.

Two facts found in the code:

* **Android**: the id the app keeps today is the phone's software version, the
  same on every phone of that model. It cannot be used. Step 1 reads Android's
  real per-phone id (a few native lines, no new package). Side effect of the
  old id, minor: one person with two identical Android phones gets
  notifications on only one. The same fix cures it.
* **iPhone**: the id resets if every Reacti app is removed and installed again.
  That is the known ceiling. The stronger tool (Apple DeviceCheck, Play
  Integrity) needs keys and set-up; add it only if the simple limit is beaten.

Old app versions do not send the id, so the limit starts with the new version.

## 5. Age 16+

* Instagram, Snapchat and TikTok ask for a birthday and trust it. Face or ID
  checks come later, only on suspicion. Heavy and costly; not for Reacti now.
* Google and Apple sign-in do **not** give a birthday. So we ask it on that
  path too, with the same hard stop.
* Later, optional: Apple and Google Play can tell an app an age band (16 to 17,
  18+ and so on), today only where the law demands it. A possible second check,
  never the only one. Not in this plan.

## 6. Steps

### Step 1: short form, your @name, account limit

Only our code. No outside party. One branch, ships in the next normal release.

App:
* Remove Phone and Confirm password from the form.
* "Your @name" screen after the email code. Reuses the rules and the field of
  the Edit Profile dialog (`choose_username_dialog.dart`).
* Phone prompt on the Contacts screen.
* Send the phone's id with the sign-up (Android: the real id, see section 4).
* Events: @name kept or changed, and which rule stopped a form from being
  sent. Today we cannot see why people leave the form; after this we can.

Server:
* "Is this @name free?" check, reusing `UsernameService::problem()`.
* The first pick at sign-up is free: it does not use the one change per 14
  days, and the automatic name is not held.
* The account limit: one setting (default 3), one new column.
* Test the suggestion for names not in Latin letters (Hebrew, Arabic). Not
  checked yet; if it comes out empty or odd, fix it here.

**Safe in any release order** (the app goes live before the server):

| | What happens |
|---|---|
| New app, old server | The app still sends the password twice behind the scenes, so sign-up works. The server does not offer the @name pick yet, so that screen is skipped. Same as today, two fields shorter. |
| Old app, new server | Works as today. No limit for it, no @name screen. |
| New app, new server | Everything. |

### Step 2: Google + Apple

Own branch until all of it works: it waits on set-up at Google and Apple and
on the policy text. The buttons sit behind a switch, off unless turned on.

* iPhone: Apple + Google. Android: Google. Apple's rule 4.8 demands Apple
  sign-in once Google is offered on iPhone.
* App: buttons above the email form on the login and sign-up screens. Two new
  packages (`google_sign_in`, `sign_in_with_apple`); nothing installed does it.
* Server: one new entry point. It checks the proof from Google / Apple with a
  library the server already has (`firebase/php-jwt`), then:
  known account: log in. Same checked email as an existing account: link it
  and log in. New person: birthday + @name, then create.
* A Google / Apple account has no password. If the person ever wants one,
  "Forgot password" already sets it.
* Apple "hide my email" gives a relay address. That is a new account by design.
* Delete Account also cancels the Apple link (Apple requires it).
* Privacy policy and the store privacy forms name Google and Apple.
* Release order: app with the switch off, then server, Achia confirms on
  staging, then the switch goes on in production (Achia's yes for the switch).

### Parked until AWS

SMS code at sign-up. Decided by Achia 12-23.

## 7. Testing on staging

The route is the same for both steps:

1. Branch, testing lab green.
2. Achia's yes, merge into develop. **The staging server updates by itself on
   that merge.**
3. Achia's yes, one staging build (iPhone: TestFlight. Android: the "Reacti
   Staging" app that sits beside the real one).
4. Achia runs the list below and says confirmed, naming the build.

Good to know:
* Staging sends real code emails.
* Staging keeps test accounts (only chats are cleaned daily), so each test
  needs a new email. Use Gmail's "+" trick: `yourname+t1@gmail.com`,
  `yourname+t2@...` all arrive in one inbox.
* Analytics from staging are tagged, so test sign-ups never mix into the
  production numbers.

### Step 1 list (about 10 minutes, on the iPhone)

| # | Do | Expect |
|---|---|---|
| 1 | **Before** installing the new build: sign up once on the staging build already on the phone | Works as today. Proves old apps live on with the new server. |
| 2 | Install the new build, open Sign up | 5 fields, no Phone, no Confirm password, eye icon on the password |
| 3 | Sign up with a new email | Code arrives, then "Your @name" with a suggestion |
| 4 | Type a taken @name (your own), then a free one | "Taken" at once, then "Free"; Continue saves it |
| 5 | Edit Profile, change the @name | Allowed: the sign-up pick did not use up the one change |
| 6 | Sign up again, close the app on the @name screen, open it | You are in, with the suggested name |
| 7 | Sign up with a birthday under 16 | Stopped, no account |
| 8 | Sign up with a Hebrew name | The suggestion is a readable @name |
| 9 | A 4th new account from the same phone | Refused with a clear message |
| 10 | Delete one of those accounts in the app, sign up again | Works |
| 11 | Contacts screen | The "add your number" line shows; adding a number works |

The testing lab does not hit the limit (it is off on the lab's throwaway
server). On staging it stays at 3, the same as production, so row 9 is real.
"New app, old server" cannot be seen on staging, because the staging server is
already new. Automated tests cover it.

### Step 2: set-up on staging first

All of it is done for the staging apps first, checked there, and only then
repeated for production.

| What | Where | Who |
|---|---|---|
| Google sign-in ids for the staging apps (iPhone, Android, server) | Google Cloud | Achia signed in, Claude drives |
| "Sign in with Apple" on the staging app + a new signing profile | Apple Developer | Achia signed in, Claude drives |
| New profile into the build secrets | GitHub | Claude |
| One Apple key (to cancel the link on Delete Account) | Apple Developer, then the staging server | Achia signed in, Claude drives |
| Our sending address registered for Apple's relay emails | Apple Developer | Achia signed in, Claude drives |
| The ids on the staging server | Staging deploy | Claude, Achia checks on staging |
| Switch on in staging builds only | Build file (`flag.social_signin`) | Claude |

Order that keeps builds working: the new signing profile goes in **before** the
app change merges. An old app signs fine with the new profile; the new app
does not sign with the old one.

Production builds do not carry the switch, so the buttons stay hidden there
until Achia says to turn it on.

### Step 2 list (about 15 minutes)

| # | Do | Expect |
|---|---|---|
| 1 | Continue with Google, a Google account new to Reacti | Birthday + @name screen, then in |
| 2 | Same, birthday under 16 | Stopped, no account |
| 3 | Log out, Continue with Google again | Straight in, same account |
| 4 | Continue with Google using the email of an existing email account | Lands in that same account, chats are there |
| 5 | Open the Google sheet, then cancel | Back on the login screen, no error |
| 6 | Continue with Apple, share my email | Birthday + @name, then in |
| 7 | Continue with Apple, hide my email | A new, separate account |
| 8 | Delete Account on an Apple account | iPhone Settings no longer lists Reacti Staging under Sign in with Apple |
| 9 | Sign up by email | Still works as in Step 1 |
| 10 | On an Android phone: rows 1, 3, 5 | Same results |

To repeat an Apple test: iPhone Settings, your name, Sign in with Apple,
Reacti Staging, Stop Using.

Row 10 needs a real Android phone in someone's hand. The lab cannot press
Google's or Apple's own screens.

## 8. Automated tests

* Server: each new rule (free first pick, name check, account limit and its
  off setting, Google / Apple proof that is good, expired, or made for another
  app, link by email, under 16 refused on the Google path, Apple link
  cancelled on delete).
* App: the short form, the @name screen, the skip when the server is old, the
  birthday + @name screen after Google.
* Lab: `integration_test/signup_test.dart` updated to the new flow, on Android
  and iPhone.
* The reaction-recording flow is not touched.

## 9. How we know it worked

PostHog, production only, per platform: saw the form, sent it, passed the
code, account made. Baseline is the table in section 1. With numbers this
small, read the direction, not the decimals. Step 2 adds "how they signed up"
(email, Google, Apple) to the same view.

## 10. What needs Achia

* Step 1: the approvals only (merge, staging build, the staging list).
* Step 2: being signed in at Google Cloud and Apple Developer while Claude
  drives; the privacy policy wording; App Store privacy answers; Play Data
  safety form; an Android phone for row 10; the yes for the production switch.

## 11. Not doing

* SMS codes (until AWS), face or ID age checks, Firebase Auth, Facebook login.
* Treating Gmail "+" addresses as one email. The phone limit covers it, and
  the "+" trick is how staging gets tested. Add if abuse shows up.
* One question per screen (Instagram style). A bigger rebuild; revisit if the
  short form is not enough.
* Asking existing users to pick an @name again. Edit Profile already nudges.

## 12. Sources

How other apps do it: Instagram, Snapchat, TikTok, BeReal, WhatsApp, Telegram
sign-up flows (own knowledge + pages below). Google's numbers are published by
Google, so read them as best cases.

* https://developers.google.com/identity/sign-in/case-studies
* https://developers.google.com/identity/sign-in/case-studies/pinterest
* https://developers.google.com/identity/sign-in/case-studies/reddit
* https://developers.google.com/identity/gsi/web/guides/verify-google-id-token
* https://developers.google.com/identity/sign-in/ios/backend-auth
* https://newsroom.snap.com/username-change
* https://about.fb.com/news/2022/06/new-ways-to-verify-age-on-instagram/
* https://www.biometricupdate.com/202601/tiktok-rolls-out-yoti-fae-across-europe-as-social-media-debate-rages
* https://developer.android.com/google/play/age-signals/v3/use-age-signals-api
* https://android-developers.googleblog.com/2026/07/google-play-age-signals-api-safer-experiences.html
* https://median.co/blog/new-age-verification-laws-2026
* https://developer.apple.com/videos/play/wwdc2021/10110/
* https://android-developers.googleblog.com/2025/10/stronger-threat-detection-simpler.html
