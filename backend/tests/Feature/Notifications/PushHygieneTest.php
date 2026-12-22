<?php

namespace Tests\Feature\Notifications;

use App\Helpers\Helper;
use App\Models\FirebaseTokens;
use App\Models\User;
use App\Services\FirebaseTokenService;
use App\Services\Notifier;
use App\Services\PushNotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Kreait\Firebase\Contract\Messaging;
use Kreait\Firebase\Exception\Messaging\NotFound;
use Kreait\Firebase\Messaging\CloudMessage;
use Kreait\Laravel\Firebase\Facades\Firebase;
use Mockery;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\RecordingPush;
use Tests\TestCase;

/**
 * Pushes land on the right phone (notifications review round 1):
 * dead phones are forgotten, one phone belongs to one account, phones
 * unused for 60 days are pruned, hidden previews use words that fit the
 * kind of push, and every push carries its kind for measuring.
 */
class PushHygieneTest extends TestCase
{
    use RefreshDatabase;

    private function token(User $user, string $token, string $device): FirebaseTokens
    {
        return FirebaseTokens::create(['user_id' => $user->id, 'device_id' => $device, 'token' => $token]);
    }

    #[Test]
    public function a_token_firebase_no_longer_knows_is_deleted_and_the_rest_kept(): void
    {
        $user = User::factory()->create();
        $this->token($user, 'dead-token', 'old-phone');
        $this->token($user, 'live-token', 'new-phone');
        $messaging = Mockery::mock(Messaging::class);
        $messaging->shouldReceive('send')->andReturnUsing(function (CloudMessage $m) {
            if (($m->jsonSerialize()['token'] ?? null) === 'dead-token') {
                throw NotFound::becauseTokenNotFound('dead-token');
            }

            return [];
        });
        Firebase::shouldReceive('messaging')->andReturn($messaging);

        app(PushNotificationService::class)->sendToUser($user->fresh(), ['title' => 'Hi', 'body' => 'there', 'icon' => '']);

        $this->assertSame(['live-token'], FirebaseTokens::pluck('token')->all());
    }

    #[Test]
    public function other_send_failures_keep_the_token(): void
    {
        $user = User::factory()->create();
        $this->token($user, 'flaky-token', 'phone');
        $messaging = Mockery::mock(Messaging::class);
        $messaging->shouldReceive('send')->andThrow(new \RuntimeException('network down'));
        Firebase::shouldReceive('messaging')->andReturn($messaging);

        app(PushNotificationService::class)->sendToUser($user->fresh(), ['title' => 'Hi', 'body' => 'there', 'icon' => '']);

        $this->assertSame(1, FirebaseTokens::count());
    }

    #[Test]
    public function a_phone_that_signs_into_another_account_leaves_the_old_one(): void
    {
        [$old, $new] = User::factory()->count(2)->create();
        $this->token($old, 'shared-phone-token', 'phone-a');

        app(FirebaseTokenService::class)->store($new, 'shared-phone-token', 'phone-a');

        $this->assertSame([$new->id], FirebaseTokens::pluck('user_id')->all());
    }

    #[Test]
    public function tokens_not_registered_for_60_days_are_pruned(): void
    {
        $user = User::factory()->create();
        $stale = $this->token($user, 'stale', 'p1');
        $stale->forceFill(['updated_at' => now()->subDays(61)])->saveQuietly();
        $this->token($user, 'fresh', 'p2');

        $this->assertSame(1, FirebaseTokenService::pruneStale());
        $this->assertSame(['fresh'], FirebaseTokens::pluck('token')->all());
    }

    #[Test]
    public function hidden_previews_use_words_that_fit_the_push(): void
    {
        $push = new RecordingPush;
        $this->app->instance(PushNotificationService::class, $push);
        $maya = User::factory()->create(['notification_prefs' => ['preview' => false]]);
        $notifier = app(Notifier::class);

        $notifier->notify($maya, 'friend_requests', ['title' => 'Dana', 'body' => 'Dana wants to be friends', 'hidden' => 'Friend request']);
        $notifier->notify($maya, 'reactions', ['title' => 'Dana', 'body' => "Dana's reaction is back"]);
        $notifier->notify($maya, 'messages', ['title' => 'Dana', 'body' => 'secret']);

        $sent = $push->to($maya);
        $this->assertSame(['Friend request', 'New reaction', 'New message'], array_column($sent, 'body'));
        $this->assertArrayNotHasKey('hidden', $sent[0]);
    }

    #[Test]
    public function every_push_carries_its_kind(): void
    {
        $push = new RecordingPush;
        $this->app->instance(PushNotificationService::class, $push);
        $maya = User::factory()->create();

        app(Notifier::class)->notify($maya, 'reactions', ['title' => 'Dana', 'body' => 'x', 'data' => ['type' => 'chat_1to1']]);

        $this->assertSame(['type' => 'chat_1to1', 'kind' => 'reactions'], $push->to($maya)[0]['data']);
    }

    #[Test]
    public function the_kind_labels_firebase_delivery_reports(): void
    {
        $message = Helper::buildPushMessage('device-token', [
            'title' => 'Dana', 'body' => 'x', 'icon' => '', 'data' => ['kind' => 'reactions'],
        ])->jsonSerialize();

        $this->assertSame('reactions', $message['fcm_options']['analytics_label'] ?? null);
    }
}
