<?php

namespace Tests\Feature\Chat;

use App\Events\MessageEmojiEvent;
use App\Models\Chat;
use App\Models\FirebaseTokens;
use App\Models\Friend;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\User;
use App\Services\PushNotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Storage;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\RecordingPush;
use Tests\TestCase;

/**
 * WhatsApp's emoji reactions: one per person per message, changed or taken
 * off, shown in the chat, live to the open chat, never on one-time media,
 * only between friends, and only the author is told.
 */
class EmojiTest extends TestCase
{
    use RefreshDatabase;

    private RecordingPush $push;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        $this->push = new RecordingPush;
        $this->app->instance(PushNotificationService::class, $this->push);
    }

    /** @return array{User, User, int} author, friend, the author's message id */
    private function textBetweenFriends(): array
    {
        [$author, $friend] = User::factory()->count(2)->create(['first_name' => 'Maya']);
        FirebaseTokens::create(['user_id' => $author->id, 'device_id' => 'd', 'token' => 't']);
        $this->makeFriends($author, $friend);
        $id = $this->actingAs($author, 'api')
            ->postJson("/api/auth/chat/send/{$friend->id}", ['text' => 'hi'])
            ->assertOk()->json('data.chat.id');

        return [$author->fresh(), $friend, (int) $id];
    }

    private function emoji(User $by, string $type, int $id, ?string $emoji)
    {
        return $this->actingAs($by, 'api')->putJson('/api/auth/message/emoji', [
            'type' => $type, 'message_id' => $id, 'emoji' => $emoji,
        ]);
    }

    #[Test]
    public function an_emoji_shows_in_the_chat_and_tells_only_the_author(): void
    {
        [$author, $friend, $id] = $this->textBetweenFriends();
        $this->push->sent = [];

        $this->emoji($friend, 'single', $id, '😂')->assertOk()
            ->assertJsonPath('data.emojis.0.emoji', '😂')
            ->assertJsonPath('data.emojis.0.user_id', $friend->id);

        $row = collect($this->actingAs($author, 'api')->getJson("/api/auth/chat/conversation/{$friend->id}")->json('data.chat'))
            ->firstWhere('id', $id);
        $this->assertSame('😂', $row['emojis'][0]['emoji']);
        $this->assertSame(['Maya reacted 😂 to your message'], array_column($this->push->to($author), 'body'));
        $this->assertSame((string) $id, $this->push->to($author)[0]['data']['messageId']);
    }

    #[Test]
    public function one_per_person_changed_or_taken_off_and_my_own_is_quiet(): void
    {
        [$author, $friend, $id] = $this->textBetweenFriends();
        $this->emoji($friend, 'single', $id, '😂')->assertOk();
        $this->emoji($friend, 'single', $id, '❤️')->assertOk()->assertJsonCount(1, 'data.emojis')
            ->assertJsonPath('data.emojis.0.emoji', '❤️');
        $this->emoji($friend, 'single', $id, null)->assertOk()->assertJsonCount(0, 'data.emojis');

        $this->push->sent = [];
        $this->emoji($author, 'single', $id, '👍')->assertOk();
        $this->assertSame([], $this->push->to($author));
    }

    #[Test]
    public function the_open_chat_hears_it_live(): void
    {
        [, $friend, $id] = $this->textBetweenFriends();
        Event::fake([MessageEmojiEvent::class]);

        $this->emoji($friend, 'single', $id, '🙏')->assertOk();

        Event::assertDispatched(MessageEmojiEvent::class, fn ($e) => $e->messageId === $id && $e->emojis[0]['emoji'] === '🙏');
    }

    #[Test]
    public function refused_for_strangers_ex_friends_one_time_media_and_words(): void
    {
        [$author, $friend, $id] = $this->textBetweenFriends();
        $stranger = User::factory()->create();
        $this->emoji($stranger, 'single', $id, '😂')->assertNotFound();
        $this->emoji($friend, 'single', $id, 'lol')->assertUnprocessable();
        $this->emoji($friend, 'single', 999999, '😂')->assertNotFound();

        Chat::whereKey($id)->update(['one_time' => true]);
        $this->emoji($friend, 'single', $id, '😂')->assertStatus(422);

        Chat::whereKey($id)->update(['one_time' => false]);
        Friend::query()->delete();
        $this->emoji($friend, 'single', $id, '😂')->assertForbidden();
    }

    #[Test]
    public function in_a_group_members_react_and_the_author_hears_under_the_group_name(): void
    {
        [$author, $member, $outsider] = User::factory()->count(3)->create(['first_name' => 'Dana']);
        FirebaseTokens::create(['user_id' => $author->id, 'device_id' => 'd', 'token' => 't']);
        $group = Group::factory()->create(['created_by' => $author->id, 'name' => 'Weekend']);
        foreach ([$author, $member] as $m) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $m->id]);
        }
        $msg = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $author->id, 'file' => 'a/b.jpg']);

        $this->emoji($outsider, 'group', $msg->id, '😮')->assertNotFound();
        $this->emoji($member, 'group', $msg->id, '😮')->assertOk();

        $sent = $this->push->to($author->fresh());
        $this->assertSame('Weekend', $sent[0]['title']);
        $this->assertSame('Dana reacted 😮 to your photo', $sent[0]['body']);
        $row = collect($this->actingAs($author, 'api')->getJson("/api/auth/group/{$group->id}/messages")->json('data.messages'))
            ->firstWhere('id', $msg->id);
        $this->assertSame('😮', $row['emojis'][0]['emoji']);
    }

    #[Test]
    public function the_chats_list_shows_the_newest_emoji_until_a_new_message(): void
    {
        [$author, $friend, $id] = $this->textBetweenFriends();
        $this->travel(5)->seconds();
        $this->emoji($friend, 'single', $id, '😂')->assertOk();

        $row = fn () => collect($this->actingAs($author, 'api')->getJson('/api/auth/chat/list')->json('data.chats'))
            ->firstWhere('id', $friend->id);
        $this->assertSame('Maya reacted 😂 to "hi"', $row()['last_message']);

        $this->travel(5)->seconds();
        $this->actingAs($friend, 'api')->postJson("/api/auth/chat/send/{$author->id}", ['text' => 'later'])->assertOk();
        $this->assertSame('later', $row()['last_message']);
    }
}
