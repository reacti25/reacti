<?php

namespace Tests\Feature\Privacy;

use App\Models\DynamicPage;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * GET /privacy-policy reads a row from `dynamic_pages` keyed by
 * page_slug='privacy-policy'. Tests cover the seeded-page path, the
 * empty-data path (controller returns null data, not 404), and the
 * auth gate.
 */
class PrivacyTest extends TestCase
{
    use RefreshDatabase;

    /** Start with no pages: a migration adds the privacy policy page. */
    protected function setUp(): void
    {
        parent::setUp();
        DynamicPage::query()->delete();
    }

    /**
     * Happy path: a `privacy-policy` row is seeded in `dynamic_pages`,
     * the endpoint returns it inside the standard envelope. We assert
     * on `data.page_slug` to confirm the controller is fetching the
     * right row (vs. some other slug it might pick up by mistake).
     */
    #[Test]
    public function privacy_policy_endpoint_returns_the_page_when_one_exists(): void
    {
        $user = User::factory()->create();
        DynamicPage::create([
            'page_slug' => 'privacy-policy',
            'page_title' => 'Privacy Policy',
            'page_content' => '<p>your data is yours</p>',
        ]);

        $resp = $this->actingAs($user, 'api')->getJson('/api/privacy-policy');
        $resp->assertOk();
        $resp->assertJsonPath('status', true);
        $resp->assertJsonPath('data.page_slug', 'privacy-policy');
    }

    /**
     * No seeded row → the controller returns `data: null` with a 200,
     * NOT a 404. Tests pin this so a future change to "return 404 if
     * missing" is caught (it would break clients that expect 200 +
     * null).
     */
    #[Test]
    public function privacy_policy_returns_null_data_when_no_page_seeded(): void
    {
        $user = User::factory()->create();
        $resp = $this->actingAs($user, 'api')->getJson('/api/privacy-policy');
        $resp->assertOk();
        $resp->assertJsonPath('data', null);
    }

    /**
     * The December 2026 migration replaces the old text, and both the app's
     * endpoint and the web page show the new one, formatted.
     */
    #[Test]
    public function the_december_2026_policy_replaces_the_old_text(): void
    {
        DynamicPage::create([
            'page_slug' => 'privacy-policy',
            'page_title' => 'Privacy Policy',
            'page_content' => '<p>the old text</p>',
        ]);
        DynamicPage::create([
            'page_slug' => 'another-page',
            'page_title' => 'Another page',
            'page_content' => '<p>untouched</p>',
        ]);

        (require database_path('migrations/2026_12_17_000000_publish_privacy_policy_2026_12.php'))->up();

        $this->get('/privacy-policy')->assertOk()
            ->assertDontSee('the old text')
            ->assertSee('<h2>3. Who can see what</h2>', false)
            ->assertSee('<strong>Watch together</strong>', false)
            ->assertDontSee('**');
        $this->actingAs(User::factory()->create(), 'api')->getJson('/api/privacy-policy')
            ->assertJsonPath('data.page_title', 'Privacy Policy')
            ->assertSee('Watch together');
        $this->assertSame('<p>untouched</p>', DynamicPage::where('page_slug', 'another-page')->value('page_content'));
    }

    /** A server that has no privacy page yet (staging) gets one. */
    #[Test]
    public function the_december_2026_policy_adds_the_page_when_there_is_none(): void
    {
        (require database_path('migrations/2026_12_17_000000_publish_privacy_policy_2026_12.php'))->up();

        $this->get('/privacy-policy')->assertOk()->assertSee('<h2>3. Who can see what</h2>', false);
        $this->assertDatabaseCount('dynamic_pages', 1);
    }

    /** No auth → 401. The endpoint sits behind auth:api in the routes file. */
    #[Test]
    public function privacy_policy_requires_auth(): void
    {
        $this->getJson('/api/privacy-policy')->assertStatus(401);
    }
}
