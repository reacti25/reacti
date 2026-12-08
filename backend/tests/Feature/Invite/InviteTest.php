<?php

namespace Tests\Feature\Invite;

use App\Models\Friend;
use App\Models\Invite;
use App\Models\User;
use App\Services\PushNotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\RecordingPush;
use Tests\TestCase;

/**
 * Feature coverage for the personal-invite endpoints (Feature 5): minting a
 * code, resolving it to a public inviter profile, and one-tap connect.
 */
class InviteTest extends TestCase
{
    use RefreshDatabase;

    // -------- mint --------

    /** Minting requires auth. */
    #[Test]
    public function mint_requires_auth(): void
    {
        $this->postJson('/api/invites')->assertStatus(401);
    }

    /** Minting returns a code and is idempotent (one reusable code per user). */
    #[Test]
    public function mint_returns_a_stable_code(): void
    {
        $user = User::factory()->create();

        $first = $this->actingAs($user, 'api')->postJson('/api/invites');
        $first->assertOk()->assertJsonPath('success', true);
        $code = $first->json('data.code');
        $this->assertNotEmpty($code);

        // Second call returns the SAME code, and only one row exists.
        $second = $this->actingAs($user, 'api')->postJson('/api/invites');
        $this->assertSame($code, $second->json('data.code'));
        $this->assertSame(1, Invite::where('inviter_id', $user->id)->count());
    }

    // -------- resolve --------

    /** Resolving is public and returns only non-PII inviter fields. */
    #[Test]
    public function resolve_returns_public_inviter_without_pii(): void
    {
        $inviter = User::factory()->create([
            'first_name' => 'Jon', 'phone' => '+15551234567', 'email' => 'jon@example.com',
        ]);
        $invite = Invite::create(['inviter_id' => $inviter->id, 'code' => 'abc123xyz']);

        // No auth header — public route.
        $resp = $this->getJson("/api/invites/{$invite->code}");
        $resp->assertOk();
        $resp->assertJsonPath('data.first_name', 'Jon');
        $resp->assertJsonPath('data.id', $inviter->id);

        // Never leak PII on the public endpoint.
        $data = $resp->json('data');
        $this->assertArrayNotHasKey('phone', $data);
        $this->assertArrayNotHasKey('email', $data);
    }

    /** An unknown code is a 404. */
    #[Test]
    public function resolve_unknown_code_is_404(): void
    {
        $this->getJson('/api/invites/nope404')->assertStatus(404);
    }

    // -------- connect --------

    /** Connect requires auth. */
    #[Test]
    public function connect_requires_auth(): void
    {
        $this->postJson('/api/invites/whatever/connect')->assertStatus(401);
    }

    /** Connecting creates the mutual friendship with the inviter. */
    #[Test]
    public function connect_creates_mutual_friendship(): void
    {
        $inviter = User::factory()->create();
        $invitee = User::factory()->create();
        $invite = Invite::create(['inviter_id' => $inviter->id, 'code' => 'connectme1']);

        $this->actingAs($invitee, 'api')
            ->postJson("/api/invites/{$invite->code}/connect")
            ->assertOk()
            ->assertJsonPath('data.inviter_id', $inviter->id);

        $this->assertDatabaseHas('friends', ['user_id' => $inviter->id, 'friend_id' => $invitee->id]);
        $this->assertDatabaseHas('friends', ['user_id' => $invitee->id, 'friend_id' => $inviter->id]);
    }

    /** Connecting is idempotent — a second tap doesn't duplicate rows. */
    #[Test]
    public function connect_is_idempotent(): void
    {
        $inviter = User::factory()->create();
        $invitee = User::factory()->create();
        $invite = Invite::create(['inviter_id' => $inviter->id, 'code' => 'connectme2']);

        $this->actingAs($invitee, 'api')->postJson("/api/invites/{$invite->code}/connect")->assertOk();
        $this->actingAs($invitee, 'api')->postJson("/api/invites/{$invite->code}/connect")->assertOk();

        $this->assertSame(2, Friend::whereIn('user_id', [$inviter->id, $invitee->id])->count());
    }

    /** Connecting to your own code is a harmless no-op (no self-friendship). */
    #[Test]
    public function connect_to_own_code_is_a_noop(): void
    {
        $user = User::factory()->create();
        $invite = Invite::create(['inviter_id' => $user->id, 'code' => 'selfcode12']);

        $this->actingAs($user, 'api')->postJson("/api/invites/{$invite->code}/connect")->assertOk();

        $this->assertSame(0, Friend::where('user_id', $user->id)->count());
    }

    /** Connecting with an unknown code is a 404. */
    #[Test]
    public function connect_unknown_code_is_404(): void
    {
        $user = User::factory()->create();
        $this->actingAs($user, 'api')->postJson('/api/invites/ghost999/connect')->assertStatus(404);
    }

    // -------- landing page --------

    /** The web landing at /i/{code} greets with the inviter and the App Store
     *  link (the download path for people without the app). The raw code is no
     *  longer surfaced — the demo's payoff shouldn't carry invite plumbing. */
    #[Test]
    public function landing_page_shows_inviter_and_store_link(): void
    {
        $inviter = User::factory()->create(['first_name' => 'Jon']);
        Invite::create(['inviter_id' => $inviter->id, 'code' => 'landcode12']);

        $resp = $this->get('/i/landcode12');
        $resp->assertOk();
        $resp->assertSee('Jon');
        $resp->assertSee('id6755814897'); // App Store link

        // The code must not be shown as COPY. It is now present once in the
        // page's script, where the funnel beacon needs it to know which invite
        // it is reporting — which leaks nothing, since the code is in the URL
        // the visitor followed to get here. What this guards is the demo's
        // payoff not carrying invite plumbing in front of the reader.
        $body = $resp->getContent();
        $this->assertSame(
            1,
            substr_count($body, 'landcode12'),
            'the code should appear only in the beacon script, never as copy',
        );
    }

    /** The Android upload key's public fingerprint, shared with the app's CI
     *  signing check, so the two can never disagree. */
    private function uploadKeyFingerprint(): string
    {
        return trim(file_get_contents(base_path('../app/android/upload-key.sha256')));
    }

    /** Production's assetlinks.json lets the production Android app, signed
     *  with the upload key, open reacti.io links (Android plan, Step 8). */
    #[Test]
    public function assetlinks_on_production_names_the_production_app(): void
    {
        $resp = $this->get('/.well-known/assetlinks.json');

        $resp->assertOk()->assertHeader('Content-Type', 'application/json');
        $target = $resp->json('0.target');
        $this->assertSame('android_app', $target['namespace']);
        $this->assertSame('com.reacti.app', $target['package_name']);
        $this->assertContains($this->uploadKeyFingerprint(), $target['sha256_cert_fingerprints']);
        $this->assertContains('delegate_permission/common.handle_all_urls', $resp->json('0.relation'));
    }

    /** Users who install from Google Play get an app re-signed with Google's
     *  app-signing key, so production must list that key too, or invite links
     *  open the browser for every store install. Staging is never distributed
     *  through Play and must not list it. */
    #[Test]
    public function assetlinks_lists_play_signing_key_on_production_only(): void
    {
        $play = trim(file_get_contents(base_path('../app/android/play-signing-key.sha256')));

        $this->assertContains($play, $this->get('/.well-known/assetlinks.json')->json('0.target.sha256_cert_fingerprints'));
        $this->assertNotContains($play, $this->get('http://staging.reacti.io/.well-known/assetlinks.json')->json('0.target.sha256_cert_fingerprints'));
    }

    /** The staging host must name only the staging app: the Android twin of
     *  the AASA bug where one installed app stole the other's invite links. */
    #[Test]
    public function assetlinks_on_staging_names_only_the_staging_app(): void
    {
        $resp = $this->get('http://staging.reacti.io/.well-known/assetlinks.json');

        $resp->assertOk();
        $this->assertSame(['com.reacti.app.staging'], array_column(array_column($resp->json(), 'target'), 'package_name'));
        $this->assertContains($this->uploadKeyFingerprint(), $resp->json('0.target.sha256_cert_fingerprints'));
    }

    /** The shipped static files (what nginx actually serves) each declare only
     *  their own app; the deploys swap in the staging one on staging. */
    #[Test]
    public function shipped_assetlinks_files_each_declare_only_their_own_app(): void
    {
        $dir = public_path('.well-known');
        $packages = fn (string $file) => array_column(array_column(
            json_decode(file_get_contents("{$dir}/{$file}"), true), 'target'), 'package_name');

        $this->assertSame(['com.reacti.app'], $packages('assetlinks.json'));
        $this->assertSame(['com.reacti.app.staging'], $packages('assetlinks.json.staging'));
    }

    private const ANDROID_UA = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0 Mobile Safari/537.36';

    private const IPHONE_UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

    private const PLAY_URL = 'https://play.google.com/store/apps/details?id=com.reacti.app';

    /** Before a Play link is configured, Android visitors still get the App
     *  Store: a Play button with nowhere to go would be worse than none. */
    #[Test]
    public function android_visitor_gets_the_app_store_until_a_play_link_is_set(): void
    {
        config(['reacti.play_store_url' => null]);

        $resp = $this->withHeader('User-Agent', self::ANDROID_UA)->get('/i/nope404');

        $resp->assertOk()->assertSee('id6755814897')->assertDontSee('Google Play');
    }

    /** Once the Play link is set, Android visitors get Google Play instead of
     *  being sent to Apple, the funnel id stays on the button, and the invite
     *  rides along as Play's install referrer. */
    #[Test]
    public function android_visitor_gets_google_play_once_configured(): void
    {
        config(['reacti.play_store_url' => self::PLAY_URL]);

        $resp = $this->withHeader('User-Agent', self::ANDROID_UA)->get('/i/nope404');

        $resp->assertOk()
            ->assertSee(self::PLAY_URL, false)
            ->assertSee('Free on Google Play')
            ->assertSee('id="store-cta"', false)
            ->assertSee('&amp;referrer=invite%3Dnope404', false)
            ->assertDontSee('id6755814897');
    }

    /** An iPhone visitor keeps the App Store whatever the Play setting. */
    #[Test]
    public function iphone_visitor_keeps_the_app_store_when_play_is_configured(): void
    {
        config(['reacti.play_store_url' => self::PLAY_URL]);

        $resp = $this->withHeader('User-Agent', self::IPHONE_UA)->get('/i/nope404');

        $resp->assertOk()->assertSee('id6755814897')->assertDontSee(self::PLAY_URL, false);
    }

    /** The Apple App Site Association is served as JSON with the app id + path,
     *  so tapping an invite link opens the app (Universal Links). */
    #[Test]
    public function aasa_declares_the_app_id_and_invite_path(): void
    {
        $resp = $this->get('/.well-known/apple-app-site-association');
        $resp->assertOk();

        $data = $resp->json();
        // Default test host resolves to the production bundle id.
        $this->assertSame('545264M5P7.com.reacti.app', $data['applinks']['details'][0]['appIDs'][0]);
        // ...and ONLY that one. Two apps declared on one host means iOS has two
        // installed apps answering the same invite link and picks either: a
        // production link opening the staging app resolves the code against the
        // staging API, where it does not exist, so the user gets "Invite not
        // found" and the link bounces. The static files under public/.well-known
        // are what actually ship (nginx serves /.well-known/* without reaching
        // Laravel), and the deploy workflows pick the right one per host.
        $this->assertCount(1, $data['applinks']['details'][0]['appIDs']);

        $components = $data['applinks']['details'][0]['components'];
        // The catch-all must still be present, or no invite link ever opens
        // the app at all.
        $catchAll = array_values(array_filter(
            $components,
            fn ($c) => $c['/'] === '/i/*' && ! ($c['exclude'] ?? false),
        ));
        $this->assertCount(1, $catchAll);
    }

    /** `?web=1` links are excluded, and the exclusion is listed FIRST.
     *
     *  iOS takes the first matching component, so order is the whole fix: put
     *  the catch-all first and the exclusion is dead, the browser keeps handing
     *  the link back to the app, and the phone is unusable again. Get it
     *  backwards the other way and no invite link opens the app at all — which
     *  is why this is pinned rather than trusted to a code comment. */
    #[Test]
    public function aasa_excludes_already_handled_links_before_the_catch_all(): void
    {
        $components = $this->get('/.well-known/apple-app-site-association')
            ->json('applinks.details.0.components');

        $this->assertTrue($components[0]['exclude'] ?? false, 'the exclusion must come first');
        $this->assertSame('/i/*', $components[0]['/']);
        $this->assertSame(['web' => '1'], $components[0]['?']);

        // ...and the plain catch-all comes after it.
        $this->assertSame('/i/*', $components[1]['/']);
        $this->assertArrayNotHasKey('exclude', $components[1]);
    }

    /** An unknown code still renders the generic landing (no inviter, no 500). */
    #[Test]
    public function landing_page_handles_unknown_code(): void
    {
        $this->get('/i/nope404')->assertOk()->assertSee('id6755814897'); // store link
    }

    /** The two shipped AASA files each declare exactly ONE app — their own.
     *
     *  These static files are what actually reach the servers: nginx serves
     *  /.well-known/* without ever reaching Laravel, so the route above is
     *  effectively test-only. The deploy workflows pick the variant per host
     *  (staging-deploy swaps the `.staging` one in; backend-deploy deletes it).
     *
     *  Declaring both apps on one host is what made a production invite link
     *  open the STAGING app, which looked up the code against the staging API,
     *  did not find it, and left the user staring at "Invite not found". */
    #[Test]
    public function shipped_aasa_files_each_declare_only_their_own_app(): void
    {
        $dir = public_path('.well-known');

        $prod = json_decode(file_get_contents($dir.'/apple-app-site-association'), true);
        $this->assertSame(
            ['545264M5P7.com.reacti.app'],
            $prod['applinks']['details'][0]['appIDs'],
        );

        $staging = json_decode(file_get_contents($dir.'/apple-app-site-association.staging'), true);
        $this->assertSame(
            ['545264M5P7.com.reacti.app.staging'],
            $staging['applinks']['details'][0]['appIDs'],
        );

        // Both keep the ?web=1 exclusion first — see the ordering test above.
        foreach ([$prod, $staging] as $doc) {
            $components = $doc['applinks']['details'][0]['components'];
            $this->assertTrue($components[0]['exclude'] ?? false);
            $this->assertSame('/i/*', $components[1]['/']);
        }
    }

    /** The landing stamps its own URL `?web=1` as soon as it renders.
     *
     *  That is what the AASA exclusion keys off: a browser sitting on a
     *  stamped URL is no longer offered to the app, so a reload (WhatsApp's
     *  in-app browser reloads on every return) cannot bounce back into it. */
    #[Test]
    public function landing_page_marks_itself_web_handled(): void
    {
        $resp = $this->get('/i/democode12');
        $resp->assertOk();
        $resp->assertSee('replaceState', false);
        $resp->assertSee('web=1', false);
    }

    /** The landing ships the interactive web demo — the sealed clip, the skip
     *  flow and the demo pages — not just a static card. */
    #[Test]
    public function landing_page_ships_the_web_demo(): void
    {
        $resp = $this->get('/i/democode12');
        $resp->assertOk();
        $resp->assertSee('/demo/friend_moment.mp4'); // the sealed clip source
        $resp->assertSee('Tap to open');             // the sealed-media step
        $resp->assertSee('getUserMedia', false);     // browser camera demo wired
        $resp->assertSee('sure you want to skip', false); // skip-confirm popup
        // Reveal pairs the media with the viewer's reaction below it (the A/B
        // winner, folded in from the old /ib variant on 2026-08-04).
        $resp->assertSee('id="revealMedia"', false);
        $resp->assertSee('id="playback"', false);
        $resp->assertSee('your reaction');
        // The countdown ring — without it first-timers think the demo hung and
        // keep tapping the screen while they're being recorded.
        $resp->assertSee('id="timer"', false);
        $resp->assertSee('Get the Reacti app'); // the store call to action
    }

    /** A refused camera keeps you on the permission page with a reason and a
     *  retry, and a reveal without a reaction says so instead of showing an
     *  empty box. An iPhone 13 tester (2026-11-18) allowed camera and mic, the
     *  browser still refused, and the page jumped to an empty reaction box. */
    #[Test]
    public function landing_page_explains_a_refused_camera_instead_of_an_empty_reaction(): void
    {
        $resp = $this->get('/i/democode12');
        $resp->assertOk();
        $resp->assertSee('id="perm-error" hidden', false);
        $resp->assertSee('open it in Safari or Chrome and try again');
        $resp->assertSee('function cameraFailed(reason)', false);
        $resp->assertSee('id="perm-reason"', false);
        // Falls back to a plainer camera ask before giving up (iPhone 13,
        // 2026-11-19: no camera where an iPhone 17 had one).
        $resp->assertSee('{ video: true }', false);
        $resp->assertSee('No reaction was recorded this time.');
    }

    /** The framing hint sits inside the seal, so it is read BEFORE the tap.
     *
     *  The front camera starts on that tap and there is no self-preview, so a
     *  hint shown any later cannot change the framing: the first and most
     *  genuine second is already a ceiling shot. Placement is the whole point
     *  of this hint, which is why it is pinned rather than merely present. */
    #[Test]
    public function landing_page_tells_you_how_to_hold_the_phone_before_the_tap(): void
    {
        $resp = $this->get('/i/democode12');

        $resp->assertOk();
        $resp->assertSee('Keep your phone at face level, like a video call.');

        // Inside the seal overlay, which is what makes it pre-tap: the seal is
        // hidden the moment the tile opens and recording begins. The timer is
        // the next element after the seal, so falling between the two pins it.
        $html = $resp->getContent();
        $seal = strpos($html, 'class="seal"');
        $hint = strpos($html, 'Keep your phone at face level, like a video call.');
        $tap = strpos($html, 'Tap to open');
        $timer = strpos($html, 'class="timer"');

        $this->assertTrue(
            $seal < $hint && $hint < $timer,
            'The framing hint must sit inside the seal, which is what makes it pre-tap.'
        );
        // Framing above the action: you read how to hold the phone, then the
        // thing you are about to tap.
        $this->assertTrue($hint < $tap, 'The hint must come above "Tap to open".');
    }

    /** The inviter hears "Dana joined from your invite" once, not on a repeat tap. */
    #[Test]
    public function the_inviter_hears_once_that_a_newcomer_joined(): void
    {
        $push = new RecordingPush;
        $this->app->instance(PushNotificationService::class, $push);
        $inviter = User::factory()->create();
        $dana = User::factory()->create(['first_name' => 'Dana']);
        $invite = Invite::create(['inviter_id' => $inviter->id, 'code' => 'joined1']);

        $this->actingAs($dana, 'api')->postJson("/api/invites/{$invite->code}/connect")->assertOk();
        $this->actingAs($dana, 'api')->postJson("/api/invites/{$invite->code}/connect")->assertOk();

        $this->assertSame(['Dana joined from your invite'], array_column($push->to($inviter), 'body'));
    }
}
