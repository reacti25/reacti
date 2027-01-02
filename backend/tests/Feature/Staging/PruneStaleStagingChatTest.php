<?php

namespace Tests\Feature\Staging;

use App\Models\Chat;
use App\Models\GroupMessage;
use App\Models\GroupMessageUserStatus;
use App\Models\Room;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\File;
use Tests\TestCase;

/**
 * Tests for the staging-only `chat:prune-stale-staging` command.
 *
 * The safety-critical cases come first: the command must delete NOTHING unless
 * both gates pass (the opt-in switch AND the staging-host identity check), so
 * production — where neither holds — can never lose data.
 */
class PruneStaleStagingChatTest extends TestCase
{
    use RefreshDatabase;

    /** Put the command in its "allowed to run" state (both gates pass). */
    private function enableStagingGates(): void
    {
        config([
            'staging.prune_enabled' => true,
            'staging.prune_host' => 'staging.reacti.io',
            'staging.prune_hours' => 24,
            'app.url' => 'https://staging.reacti.io',
        ]);
    }

    /**
     * Two users and the room they share.
     *
     * @return array{0: User, 1: User, 2: Room}
     */
    private function pair(): array
    {
        $a = User::factory()->create();
        $b = User::factory()->create();

        return [$a, $b, Room::factory()->between($a, $b)->create()];
    }

    /**
     * One message from $from to $to in their room.
     *
     * @param  array<string, mixed>  $attributes
     */
    private function message(User $from, User $to, Room $room, array $attributes = []): Chat
    {
        return Chat::factory()->create([
            'sender_id' => $from->id,
            'receiver_id' => $to->id,
            'room_id' => $room->id,
        ] + $attributes);
    }

    public function test_it_does_nothing_when_the_opt_in_switch_is_off(): void
    {
        // Gate 1 off — even though the host would be fine and the data is old.
        config([
            'staging.prune_enabled' => false,
            'app.url' => 'https://staging.reacti.io',
        ]);
        $chat = Chat::factory()->create(['created_at' => now()->subHours(48)]);

        $this->artisan('chat:prune-stale-staging')->assertSuccessful();

        $this->assertDatabaseHas('chats', ['id' => $chat->id]);
    }

    public function test_it_refuses_and_deletes_nothing_when_host_is_not_staging(): void
    {
        // Gate 1 on, but Gate 2 fails — this is the production-shaped case.
        config([
            'staging.prune_enabled' => true,
            'staging.prune_host' => 'staging.reacti.io',
            'app.url' => 'https://reacti.io', // production host
        ]);
        $chat = Chat::factory()->create(['created_at' => now()->subHours(48)]);

        $this->artisan('chat:prune-stale-staging')->assertFailed();

        $this->assertDatabaseHas('chats', ['id' => $chat->id]);
    }

    public function test_it_prunes_old_chats_and_group_messages_but_keeps_recent_ones(): void
    {
        $this->enableStagingGates();

        // One pair of users, oldest message first, as ids grow in real life.
        [$alice, $bob, $room] = $this->pair();
        $oldReaction = $this->message($bob, $alice, $room, [
            'message_type' => 'reaction',
            'created_at' => now()->subHours(30),
        ]);
        $oldChat = $this->message($alice, $bob, $room, ['created_at' => now()->subHours(25)]);
        $recentChat = $this->message($bob, $alice, $room, [
            'text' => 'still here',
            'created_at' => now()->subHours(2),
        ]);

        $oldGroup = GroupMessage::factory()->create(['created_at' => now()->subHours(25)]);
        $recentGroup = GroupMessage::factory()->create(['created_at' => now()->subHours(1)]);

        // A per-user status row hanging off the old group message must go too.
        GroupMessageUserStatus::create([
            'message_id' => $oldGroup->id,
            'user_id' => User::factory()->create()->id,
            'is_viewed' => true,
            'is_blurred' => false,
        ]);

        $this->artisan('chat:prune-stale-staging')->assertSuccessful();

        // Old content (incl. reactions) is gone — hard-deleted, not soft.
        $this->assertDatabaseMissing('chats', ['id' => $oldChat->id]);
        $this->assertDatabaseMissing('chats', ['id' => $oldReaction->id]);
        $this->assertDatabaseMissing('group_messages', ['id' => $oldGroup->id]);
        $this->assertDatabaseMissing('group_message_user_statuses', ['message_id' => $oldGroup->id]);

        // Recent content survives.
        $this->assertDatabaseHas('chats', ['id' => $recentChat->id, 'text' => 'still here']);
        $this->assertDatabaseHas('group_messages', ['id' => $recentGroup->id]);
    }

    /**
     * The point of the kept note: a tester's chat with a person must not vanish
     * from the chat list when its content is pruned, and the note must never
     * look like an unread message or sealed media.
     */
    public function test_it_keeps_the_chat_with_a_person_listed_after_its_content_is_pruned(): void
    {
        $this->enableStagingGates();

        [$alice, $bob, $room] = $this->pair();
        $older = $this->message($alice, $bob, $room, ['created_at' => now()->subHours(40)]);
        $newest = $this->message($bob, $alice, $room, [
            'text' => 'secret caption',
            'file' => 'uploads/prune-test/sealed.mp4',
            'file_type' => 'video',
            'is_blurred' => true,
            'created_at' => now()->subHours(30),
        ]);

        $this->artisan('chat:prune-stale-staging')->assertSuccessful();

        $this->assertDatabaseMissing('chats', ['id' => $older->id]);
        $this->assertDatabaseHas('chats', [
            'id' => $newest->id,
            'text' => 'Older messages were cleared.',
            'file' => null,
            'file_type' => null,
            'message_type' => 'normal',
            'status' => 'read',
            'is_blurred' => 0,
            'is_viewed' => 1,
        ]);

        $chats = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->assertOk()->json('data.chats');

        $this->assertCount(1, $chats);
        $this->assertSame($bob->id, $chats[0]['id']);
        $this->assertSame('Older messages were cleared.', $chats[0]['last_message']);
        $this->assertSame(0, $chats[0]['unread_count']);
    }

    /** A conversation the user deleted themselves is not brought back as a note. */
    public function test_it_removes_a_conversation_the_user_deleted(): void
    {
        $this->enableStagingGates();

        [$alice, $bob, $room] = $this->pair();
        $deleted = $this->message($alice, $bob, $room, ['created_at' => now()->subHours(30)]);
        $deleted->delete();

        $this->artisan('chat:prune-stale-staging')->assertSuccessful();

        $this->assertDatabaseMissing('chats', ['id' => $deleted->id]);
    }

    /** The command runs every hour, so a second run must leave the note alone. */
    public function test_a_second_run_changes_nothing(): void
    {
        $this->enableStagingGates();

        [$alice, $bob, $room] = $this->pair();
        $this->message($alice, $bob, $room, ['created_at' => now()->subHours(30)]);

        $this->artisan('chat:prune-stale-staging')
            ->expectsOutputToContain('Kept 1 chat threads')
            ->assertSuccessful();
        $this->artisan('chat:prune-stale-staging')
            ->expectsOutputToContain('Pruned 0 chats, 0 group messages, 0 media files. Kept 0 chat threads')
            ->assertSuccessful();

        $this->assertDatabaseCount('chats', 1);
    }

    public function test_it_deletes_the_media_file_of_a_pruned_message(): void
    {
        $this->enableStagingGates();

        $relativePath = 'uploads/prune-test/old-media.jpg';
        File::ensureDirectoryExists(public_path('uploads/prune-test'));
        File::put(public_path($relativePath), 'fake-bytes');

        Chat::factory()->create([
            'file' => $relativePath,
            'file_type' => 'image',
            'created_at' => now()->subHours(25),
        ]);

        $this->artisan('chat:prune-stale-staging')->assertSuccessful();

        $this->assertFileDoesNotExist(public_path($relativePath));
    }

    protected function tearDown(): void
    {
        // Clean up the media-test directory if a test left it behind.
        $dir = public_path('uploads/prune-test');
        if (File::isDirectory($dir)) {
            File::deleteDirectory($dir);
        }
        parent::tearDown();
    }
}
