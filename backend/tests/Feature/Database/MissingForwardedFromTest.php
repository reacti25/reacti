<?php

namespace Tests\Feature\Database;

use App\Models\Chat;
use App\Models\Room;
use App\Models\User;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Schema;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Forwarding to a 1:1 chat on production's `chats` table, which never had
 * `forwarded_from` (2026-12-23: "Server Error" on every such forward).
 *
 * The fresh test database has the column, so each test removes it first,
 * once its messages exist (the factory fills the column in).
 */
class MissingForwardedFromTest extends TestCase
{
    use RefreshDatabase;

    #[Test]
    public function forwarding_a_photo_fails_without_the_column_and_works_after_the_migration(): void
    {
        [$author, $peer, $target] = User::factory()->count(3)->create()->all();
        $this->makeFriends($author, $target);
        $photo = Chat::factory()->create([
            'sender_id' => $author->id,
            'receiver_id' => $peer->id,
            'room_id' => Room::factory()->between($author, $peer)->create()->id,
            'text' => '',
            'file' => 'uploads/chat/photo.jpg',
        ]);
        $this->dropColumn();

        $this->forward($photo, $author, $target)->assertStatus(500);
        $this->assertDatabaseMissing('chats', ['receiver_id' => $target->id]);

        $this->runMigration();

        $this->forward($photo, $author, $target)->assertOk()->assertJsonPath('data.forwarded_count', 1);
        $this->assertDatabaseHas('chats', [
            'receiver_id' => $target->id,
            'file' => 'uploads/chat/photo.jpg',
            'forwarded_from' => $author->id,
            // Still sealed: the recipient's reaction must be recorded.
            'is_blurred' => true,
        ]);
    }

    #[Test]
    public function the_migration_keeps_messages_and_can_run_twice(): void
    {
        $chat = Chat::factory()->create(['text' => 'already here']);
        $this->dropColumn();

        $this->runMigration();
        $this->runMigration();

        $this->assertSame('already here', $chat->fresh()->text);
        $this->assertNull($chat->fresh()->forwarded_from);
    }

    #[Test]
    public function the_schema_check_names_the_missing_column_until_it_is_added(): void
    {
        $this->dropColumn();

        $this->artisan('schema:check')
            ->expectsOutput('Missing column: chats.forwarded_from')
            ->assertFailed();

        $this->runMigration();

        $this->artisan('schema:check')->assertSuccessful();
    }

    /** Turn the fresh `chats` table into production's. */
    private function dropColumn(): void
    {
        Schema::table('chats', fn (Blueprint $table) => $table->dropConstrainedForeignId('forwarded_from'));
    }

    /** $author forwards $message to $target's 1:1 chat. */
    private function forward(Chat $message, User $author, User $target): TestResponse
    {
        return $this->actingAs($author, 'api')->postJson('/api/auth/chat/forward', [
            'message_id' => $message->id,
            'source_type' => 'single',
            'recipients' => [['type' => 'single', 'id' => $target->id]],
        ]);
    }

    /** Run the migration under test, loaded from its file. */
    private function runMigration(): void
    {
        (require database_path('migrations/2026_12_23_000000_add_missing_forwarded_from_to_chats.php'))->up();
    }
}
