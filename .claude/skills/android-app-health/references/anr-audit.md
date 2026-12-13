# ANR audit for Reacti's native Android code

Two paths: a **static audit** of the code (before a release, or when a native
file changes) and a **trace diagnosis** (when a real ANR report arrives).

## Where Flutter apps get ANRs

- The Android main thread (the "platform thread") runs: Activity lifecycle,
  `configureFlutterEngine`, every `MethodChannel` / Pigeon handler (unless the
  handler moves work elsewhere), `onRequestPermissionsResult`, `Handler(Looper.getMainLooper())`
  posts, and plugin callbacks that the plugin delivers on main.
- The Dart UI isolate is a different thread. Heavy Dart work causes dropped
  frames and freezes inside Flutter, but not a system ANR. Measure that with
  the frame metrics in `docs/analytics/perf-workflow.md`, not this audit.
- Background push handling (`firebase_messaging`) runs in its own isolate;
  keep it short anyway, because the system gives receivers a time limit.

Files in scope today: `app/android/app/src/main/kotlin/com/reacti/app/MainActivity.kt`,
`.../ClipMaker.kt`, `app/android/app/src/main/java/io/flutter/plugins/camerax/FrontVideoMirror.java`,
and any new Kotlin/Java file. Plugin code is the plugin's problem: report it,
upgrade the plugin, do not patch it in place.

## Path A: static audit, step by step

A candidate becomes a finding only if it passes steps 2, 3 and 5.

**Step 1. List candidates in the file.**
- Blocking waits: `Thread.sleep`, `Future.get()`, latches, `synchronized`
  blocks shared with background work, `runBlocking`.
- Synchronous I/O or heavy work: file copies, `ContentResolver` insert/query/
  `openOutputStream`, network (`URL(...).openStream()`), `MediaMetadataRetriever`,
  bitmap decode or scale, JSON parsing of big payloads, unbounded loops.
- Slow lifecycle work: anything heavy in `configureFlutterEngine` or
  `onCreate` (it delays the first frame and can ANR a cold start).
- Off-main View changes (step 4).

**Step 2. Prove the executing thread.** Do not assume. A MethodChannel handler
is on main. Code inside `thread { }`, an `Executor`, or a Media3 Transformer
callback thread is not. Code posted with `main.post { }` is back on main.
Trace callers one or two hops when the thread depends on them. If you cannot
show it runs on main, list it as dismissed ("thread not established").

**Step 3. Prove the call blocks.**
- A single short wait (a frame or a few) is jank, not an ANR: dismiss it.
- Reading in-memory state returns at once: dismiss it.
- Work that is quick today but would block if inputs grow is a LOW "latent"
  finding: say what change would make it block.

**Step 4. View changes off the main thread.** Changing an attached View or the
window (for example `window.addFlags`) from a worker thread is a crash risk
and, on Android 16 and older, can leak a sync barrier and freeze the main
looper. Fix at the root: deliver the result to main (`main.post`,
`runOnUiThread`) before touching UI.

**Step 5. Attribute and grade.**
- HIGH: main-thread I/O or long waits on startup, lifecycle or input paths;
  off-main View changes.
- MEDIUM: main-thread blocking on a secondary path (a user-tapped save), or
  bounded work of a few hundred milliseconds.
- LOW: latent hazards that complete quickly today.
- Report a finding in the file that owns the blocking statement, not in the
  file that only calls an interface.

**Output.** First line: `ANR risk: yes (<highest severity>)` or
`ANR risk: none found`. Then per finding: lines, thread with the call chain,
why it blocks, severity, fix. Then dismissed candidates, one line each.

### Reacti worked examples (state on 2026-12-13, re-check before quoting)

| Code | Thread | Verdict |
|---|---|---|
| `ClipMaker` "trackFace": download + frame reads | worker via `thread { }`, answer via `main.post` | dismissed: runs off main |
| `ClipMaker.addToGallery`: `resolver.insert` + stream copy | main (called from the channel handler and `onPermissionAnswer`) | MEDIUM latent; already marked `ponytail:` in the code; fix by moving the copy to a worker and answering on main |
| `ClipMaker.reportProgress` every 200 ms | main | dismissed: in-memory progress read |
| `MainActivity` `isInCall`, `setSecure`, `isTestLab` | main | dismissed: cheap system reads, window flag set on main (correct) |
| `FrontVideoMirror.withOutput` | main (Pigeon handler) | dismissed: builds a CameraX use case, no I/O |

## Path B: diagnosing a real ANR

Where reports come from: Play Console, Android vitals, ANRs (Achia has
access; Claude does not unless she grants it), `adb bugreport` from a test
phone, and Sentry's Android SDK, which can report ANRs as
"ApplicationNotResponding" events (check what the current
`sentry_flutter` version actually sends before relying on it).

Read a trace in this order:

1. **Is it this app and this moment?** The dumped process must match the ANR
   subject. A big gap between the ANR time and the dump time means the main
   thread's stack may show a later, idle moment: call it "indeterminate
   (delayed snapshot)", not "no bug".
2. **Did the user see it?** Input-dispatch ANRs and anything while the app was
   in the foreground are user-visible; background-only ANRs are silent kills.
3. **Pick one verdict** (never "mixed"):
   - `APP_DEFECT`: the main thread waits on app work (I/O, a lock held by an
     app thread that is running, a synchronous call, a deadlock, an off-main
     View change). Fix the code.
   - `APP_RESOURCE_OVERLOAD`: the phone is saturated and this app is a main
     cause (heavy CPU, GC thrash, hundreds of threads). Reduce the load.
   - `EXTERNAL_BOTTLENECK`: other processes or the kernel starve the phone and
     the app is a passive victim. **No code change**; say so plainly.
4. **If the main thread is "Blocked"**, diagnose the lock holder, not the
   waiter. If the main thread is idle in `nativePollOnce` with an immediate
   dump and no lock or I/O wait, suspect an off-main View change (step 4
   above) and look for it in background callbacks.
5. **Report**: verdict, the exact stack frames that prove it, the fix (only
   for the two app verdicts), and a prevention step (a test, a thread rule, or
   a note in the plan doc).

Fixes follow the Reacti process: a branch, a test where one is possible (Dart
side with hand-written fakes for the channel), the testing lab, and a real
phone run via `android-real-phones.yml` when the bug is device-specific.
