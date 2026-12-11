<?php

namespace Tests\Feature\Chat;

use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * The timing number a reaction carries for "watch together".
 *
 * `media_offset_ms` says where the media was when the reaction's recording
 * began. It is stored only on a reaction, comes back when the chat is
 * loaded, and stays null for an app that does not send it (every app
 * released before this).
 */
class ReactionMediaOffsetTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
    }

    /**
     * Alice seals a photo for Bob, then Bob posts a reaction with $extra.
     *
     * @param  array<string, mixed>  $extra  Extra fields of the reaction send.
     * @return array{0: User, 1: User, 2: TestResponse}
     */
    private function reactToSealedPhoto(array $extra): array
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $this->makeFriends($alice, $bob);
        $media = Chat::factory()->create([
            'sender_id' => $alice->id,
            'receiver_id' => $bob->id,
            'file' => 'uploads/chat/photo.jpg',
        ]);

        $response = $this->actingAs($bob, 'api')->post(
            "/api/auth/chat/send/{$alice->id}",
            [
                'message_type' => 'reaction',
                'reply_to_id' => $media->id,
                'file' => UploadedFile::fake()->create('reaction.mp4', 200, 'video/mp4'),
            ] + $extra,
            ['Accept' => 'application/json']
        );

        return [$alice, $bob, $response];
    }

    #[Test]
    public function a_reaction_keeps_its_offset_and_the_chat_returns_it(): void
    {
        [$alice, $bob, $response] = $this->reactToSealedPhoto(['media_offset_ms' => -350]);

        $response->assertOk();
        $this->assertSame(-350, Chat::find($response->json('data.chat.id'))->media_offset_ms);

        $thread = $this->actingAs($alice, 'api')
            ->getJson("/api/auth/chat/conversation/{$bob->id}")
            ->assertOk()
            ->json('data.chat');
        $reaction = collect($thread)->firstWhere('message_type', 'reaction');
        $this->assertSame(-350, $reaction['media_offset_ms']);
    }

    #[Test]
    public function a_reaction_from_an_older_app_has_no_offset(): void
    {
        [, , $response] = $this->reactToSealedPhoto([]);

        $response->assertOk();
        $this->assertNull(Chat::find($response->json('data.chat.id'))->media_offset_ms);
    }

    #[Test]
    public function a_normal_message_never_stores_an_offset(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $this->makeFriends($alice, $bob);

        $response = $this->actingAs($alice, 'api')->postJson(
            "/api/auth/chat/send/{$bob->id}",
            ['text' => 'hi', 'media_offset_ms' => 1200]
        );

        $response->assertOk();
        $this->assertNull(Chat::find($response->json('data.chat.id'))->media_offset_ms);
    }

    /** @return array<string, array{0: mixed}> */
    public static function badOffsets(): array
    {
        return [
            'not a number' => ['soon'],
            'more than a minute early' => [-60001],
            'more than an hour in' => [3600001],
        ];
    }

    #[Test]
    #[DataProvider('badOffsets')]
    public function an_offset_outside_the_bounds_is_refused(mixed $offset): void
    {
        [, , $response] = $this->reactToSealedPhoto(['media_offset_ms' => $offset]);

        $response->assertStatus(422);
    }

    #[Test]
    public function a_group_reaction_keeps_its_offset_and_the_thread_returns_it(): void
    {
        $owner = User::factory()->create();
        $member = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $owner->id]);
        GroupMember::factory()->admin()->create(['group_id' => $group->id, 'user_id' => $owner->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $member->id]);
        $media = GroupMessage::factory()->create([
            'group_id' => $group->id,
            'sender_id' => $owner->id,
            'file' => 'uploads/group_message/clip.mp4',
        ]);

        $this->actingAs($member, 'api')->post(
            "/api/auth/group/{$group->id}/send",
            [
                'message_type' => 'reaction',
                'reply_to_message_id' => $media->id,
                'media_offset_ms' => 480,
                'file' => UploadedFile::fake()->create('reaction.mp4', 200, 'video/mp4'),
            ],
            ['Accept' => 'application/json']
        )->assertSuccessful();

        $reaction = GroupMessage::where('message_type', 'reaction')->sole();
        $this->assertSame(480, $reaction->media_offset_ms);

        $thread = $this->actingAs($owner, 'api')
            ->getJson("/api/auth/group/{$group->id}/messages")
            ->assertOk()
            ->json('data.messages');
        $this->assertSame(480, collect($thread)->firstWhere('message_type', 'reaction')['media_offset_ms']);
    }
}
