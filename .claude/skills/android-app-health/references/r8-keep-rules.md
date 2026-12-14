# R8 and keep rules in the Reacti Android build

## How shrinking is set up today

- `app/android/app/build.gradle.kts` does not set `isMinifyEnabled`; Flutter's
  Gradle plugin enables R8 code and resource shrinking for release builds by
  default and adds Flutter's own keep rules.
- There is no `app/android/app/proguard-rules.pro`. Plugins (camera, Firebase,
  Sentry, Media3, local_auth and the rest) ship consumer keep rules inside
  their AARs, and R8 reads those automatically.
- CI's "Build Android (release)" job builds the release APK and bundle on
  every PR, so a missing-class R8 error fails the PR, and the device checks run
  the shrunk app on an emulator.
- `gradle.properties` has no `android.enableR8.fullMode=false` (full mode is
  the AGP 8 default; keep it that way).

## Recognising an R8 problem

- Works in `flutter run` (debug), fails in `flutter run --release` or a
  store build.
- `ClassNotFoundException`, `NoSuchMethodError`, `NoSuchFieldError`, a JSON or
  reflection-based library returning empty objects, or a plugin call that
  answers `MissingPluginException` only in release.
- Build-time "Missing class" errors: AGP writes suggested rules to
  `app/build/app/outputs/mapping/release/missing_rules.txt`. Read them; do not
  paste them blindly (many are `-dontwarn` lines for optional dependencies,
  which are fine only when the class truly is optional).

Useful files after a release build, all in
`app/build/app/outputs/mapping/release/`: `mapping.txt` (to read obfuscated
stacks), `configuration.txt` (every rule R8 actually used, including plugin
consumer rules), `usage.txt` (what was removed).

## Fix order

1. **Upgrade the plugin.** Most release-only crashes are fixed in the
   plugin's consumer rules. Check its changelog first.
2. **One narrow rule** for the class that is reached by reflection, JNI or a
   name in a resource. Put it in a new `app/android/app/proguard-rules.pro`
   with a comment naming the plugin, the crash and the date. Flutter's Gradle
   plugin is expected to pick that file up for release builds; confirm by
   finding your rule in `configuration.txt`. If it is missing, add
   `proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")`
   to the `release` block.
3. Prefer `-keep,allowobfuscation` or member-only rules
   (`-keepclassmembers`) over keeping whole classes by name.
4. Prove it: release build, the failing flow on the emulator lab, and the
   permission/bundle checks still green.

## Rules that are wrong or redundant (do not add them)

| Pattern | Why it is wrong |
|---|---|
| `-dontshrink`, `-dontoptimize`, `-dontobfuscate` | Switch R8 off for the whole app and every library. Never as a fix. |
| `-keep class !com.example.** { *; }` (negated) | Keeps everything except one package. Same effect as the above. |
| `-keep class androidx.** { *; }`, `kotlin.**`, `kotlinx.**` | These libraries ship their own rules; a blanket keep only bloats the app. |
| `-keep class io.flutter.** { *; }` | Flutter adds what it needs. |
| `-keep class com.google.firebase.** { *; }` and similar SDK-wide keeps | Firebase, Sentry, Media3 and CameraX ship consumer rules. |
| `-keep public class * extends android.app.Activity` (or Service, View, Fragment) | AAPT2 already keeps manifest components and classes named in XML. |
| `-keep class * implements android.os.Parcelable ...`, `-keepclassmembers enum * { *; }` | Already in `proguard-android-optimize.txt`. |
| Gson/Retrofit/coroutines blanket keeps | Not used directly in Reacti's native code; if a plugin needs them, its rules cover it. |

## Where Reacti's own native code stands

- `MainActivity`, `ClipMaker` and `FrontVideoMirror` are reached by direct
  calls, not reflection, so R8 keeps what they use without rules.
- `FrontVideoMirror` lives in the plugin's Java package and extends a
  package-private plugin class. R8 cannot break that at runtime without the
  compile failing first; if the plugin renames the class, "Build Android"
  goes red. That is by design (see the file's header comment).
- MethodChannel names (`reacti/clip_maker`, ...) are strings, not class names,
  so obfuscation does not affect them.

## AGP 9 changes that touch keep rules

When the repo moves to AGP 9 (see `agp-9-upgrade.md`):

- `android.r8.strictFullModeForKeepRules` becomes true: `-keep class A` no
  longer implies keeping A's no-argument constructor. Any rule we add that
  needs the constructor must say `-keep class A { <init>(); }`.
- `android.proguard.failOnMissingFiles` becomes true: a `proguardFiles(...)`
  entry naming a file that does not exist fails the build instead of being
  ignored. Check whether the Flutter Gradle plugin references a
  `proguard-rules.pro` that we do not have.
- `getDefaultProguardFile("proguard-android.txt")` is no longer allowed; only
  `proguard-android-optimize.txt`.
- Consumer rules with global options (`-dontoptimize` and friends) inside a
  library are ignored by the app build and listed in `configuration.txt` as
  `# REMOVED CONSUMER RULE`.
