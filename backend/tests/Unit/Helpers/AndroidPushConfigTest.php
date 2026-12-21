<?php

namespace Tests\Unit\Helpers;

use App\Helpers\Helper;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Pins the Android half of the push payload (Android plan, Step 6).
 *
 * Without a channel id, Android shows a push on a low-importance fallback
 * channel: no banner, and nothing fails loudly. The id must match the channel
 * the app creates (`kAndroidPushChannelId`); the app's
 * `android_push_config_test.dart` checks this file for the same literal.
 */
class AndroidPushConfigTest extends TestCase
{
    /** Serialise the built CloudMessage to the array FCM would receive. */
    private function payload(?int $badge = null, array $data = []): array
    {
        $message = Helper::buildPushMessage('device-token', [
            'title' => 'Avital',
            'body' => 'sent you a photo',
            'icon' => null,
            'data' => $data,
        ], $badge);

        return json_decode(json_encode($message), true);
    }

    #[Test]
    public function android_push_names_the_apps_high_importance_channel(): void
    {
        $this->assertSame(
            'high_importance_channel',
            $this->payload()['android']['notification']['channel_id']
        );
    }

    #[Test]
    public function android_push_is_sent_at_high_priority(): void
    {
        $this->assertSame('high', $this->payload()['android']['priority']);
    }

    #[Test]
    public function the_channel_does_not_drop_the_default_sound(): void
    {
        // withDefaultSounds() runs after the AndroidConfig is set; both must
        // survive in the same android.notification block.
        $notification = $this->payload()['android']['notification'];

        $this->assertSame('default', $notification['sound']);
        $this->assertSame('high_importance_channel', $notification['channel_id']);
    }

    #[Test]
    public function the_android_block_leaves_the_ios_payload_unchanged(): void
    {
        $aps = $this->payload(3)['apns']['payload']['aps'];

        $this->assertSame(3, $aps['badge']);
        $this->assertSame('default', $aps['sound']);
    }

    #[Test]
    public function each_kind_has_its_own_channel(): void
    {
        foreach (Helper::KIND_CHANNELS as $kind) {
            $this->assertSame(
                $kind,
                $this->payload(data: ['kind' => $kind])['android']['notification']['channel_id']
            );
        }
    }

    #[Test]
    public function an_unknown_kind_uses_the_fallback_channel(): void
    {
        $this->assertSame(
            'high_importance_channel',
            $this->payload(data: ['kind' => 'something_new'])['android']['notification']['channel_id']
        );
    }

    #[Test]
    public function a_chat_push_is_tagged_and_threaded_by_its_chat(): void
    {
        $single = $this->payload(data: ['type' => 'chat_1to1', 'roomId' => '12', 'kind' => 'messages']);
        $group = $this->payload(data: ['type' => 'chat_group', 'roomId' => '5', 'kind' => 'groups']);

        $this->assertSame('single:12', $single['android']['notification']['tag']);
        $this->assertSame('single:12', $single['apns']['payload']['aps']['thread-id']);
        $this->assertSame('group:5', $group['android']['notification']['tag']);
        $this->assertSame('group:5', $group['apns']['payload']['aps']['thread-id']);
    }

    #[Test]
    public function a_push_about_no_chat_has_no_tag_or_thread(): void
    {
        // Two friend requests must both stay visible, not replace each other.
        $friend = $this->payload(data: ['type' => 'friend_request', 'id' => '3', 'kind' => 'friend_requests']);

        $this->assertArrayNotHasKey('tag', $friend['android']['notification']);
        $this->assertArrayNotHasKey('thread-id', $friend['apns']['payload']['aps']);
    }

    #[Test]
    public function the_thread_keeps_the_badge_and_sound(): void
    {
        $aps = $this->payload(4, ['type' => 'chat_1to1', 'roomId' => '12'])['apns']['payload']['aps'];

        $this->assertSame(4, $aps['badge']);
        $this->assertSame('default', $aps['sound']);
        $this->assertSame('single:12', $aps['thread-id']);
    }
}
