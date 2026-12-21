<?php

namespace Tests\Feature\Chat;

use App\Events\MessageReadEvent;
use App\Events\MessageSendEvent;
use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\Room;
use App\Models\User;
use App\Services\ChatService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Storage;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

use function Illuminate\Support\defer;

/**
 * Endpoint coverage for the v1 ChatController. The send/mark-viewed
 * loop is locked by ReactionFlowTest + PatentFlowEventsTest; the
 * delete-message path is locked by MessageDeletedEventTest. This
 * file fills in: list, conversation, room, search, seen-all,
 * seen-single, delete-chat, plus the auth/validation paths missing
 * elsewhere.
 */
class ChatControllerTest extends TestCase
{
    use RefreshDatabase;

    /**
     * Boot the framework, then swap the `public` disk for an in-memory fake
     * so uploaded-media assertions stay hermetic and start from an empty disk.
     */
    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
    }

    // -------- send (auth + validation, happy path is in ReactionFlowTest) --------

    /** No auth → 401. Anonymous client cannot send chat messages. */
    #[Test]
    public function send_requires_auth(): void
    {
        $other = User::factory()->create();
        $this->postJson("/api/auth/chat/send/{$other->id}", ['text' => 'hi'])
            ->assertStatus(401);
    }

    /**
     * Sender = receiver → success:false. The controller returns 200
     * but with success:false (not a 4xx) — that's the convention for
     * this controller. Pinning this so a future change to "return 400"
     * is caught.
     */
    #[Test]
    public function send_rejects_self(): void
    {
        $user = User::factory()->create();
        $resp = $this->actingAs($user, 'api')->post(
            "/api/auth/chat/send/{$user->id}",
            ['text' => 'hi'],
            ['Accept' => 'application/json'],
        );
        // The controller answers 200 with success:false, message containing the rejection.
        $resp->assertOk();
        $resp->assertJsonPath('success', false);
    }

    /**
     * `message_type` is `nullable|in:normal,reaction` per the validator.
     * Anything else → 422. Pins the enum boundary — adding new types
     * (e.g. "audio") needs the validator updated AND this test to allow
     * the new value.
     */
    #[Test]
    public function send_rejects_message_type_outside_enum(): void
    {
        $sender = User::factory()->create();
        $receiver = User::factory()->create();

        $resp = $this->actingAs($sender, 'api')->post(
            "/api/auth/chat/send/{$receiver->id}",
            ['text' => 'hi', 'message_type' => 'bogus'],
            ['Accept' => 'application/json'],
        );
        $resp->assertStatus(422);
    }

    // -------- mark-viewed --------

    /** No auth → 401. */
    #[Test]
    public function mark_viewed_requires_auth(): void
    {
        $this->postJson('/api/auth/chat/mark-viewed/1')->assertStatus(401);
    }

    /**
     * Mark-viewed is scoped to the *receiver* of the message — a third
     * party tries to mark Bob's message and gets 404 (the lookup is
     * `where receiver_id = current user`). Critical guard: without
     * it, an attacker who guesses a message id could forge "viewed"
     * indicators.
     */
    #[Test]
    public function mark_viewed_returns_404_when_message_does_not_target_user(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $eve = User::factory()->create();
        $chat = Chat::factory()->create([
            'sender_id' => $alice->id,
            'receiver_id' => $bob->id,
        ]);

        $resp = $this->actingAs($eve, 'api')->postJson("/api/auth/chat/mark-viewed/{$chat->id}");
        $resp->assertJsonPath('success', false);
        $resp->assertJsonPath('code', 404);
    }

    // -------- list --------

    /**
     * Smoke test for the combined chat list endpoint. The auth user
     * with no conversations should still get a 200 back (empty list,
     * not a 404 or 500). The full union-of-1:1-and-groups logic is
     * implementation detail; here we just check the endpoint works.
     */
    #[Test]
    public function list_combined_returns_ok_for_authed_user(): void
    {
        $user = User::factory()->create();
        $this->actingAs($user, 'api')->getJson('/api/auth/chat/list')->assertOk();
    }

    /** No auth → 401. */
    #[Test]
    public function list_combined_requires_auth(): void
    {
        $this->getJson('/api/auth/chat/list')->assertStatus(401);
    }

    /**
     * The app asks for the list once and never requests a second page, so
     * anything past the 10 most recent chats used to vanish.
     */
    #[Test]
    public function list_combined_returns_every_chat_past_ten(): void
    {
        $alice = User::factory()->create();

        foreach (User::factory()->count(11)->create() as $other) {
            $room = Room::factory()->between($alice, $other)->create();
            Chat::factory()->create([
                'sender_id' => $other->id, 'receiver_id' => $alice->id, 'room_id' => $room->id,
            ]);
        }

        $chats = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->assertOk()->json('data.chats');

        $this->assertCount(11, $chats);
    }

    /**
     * The 1:1 unread count folds the three Reacti "unseen" signals into one
     * number from existing per-message state: unread text (status != read),
     * unopened media (is_blurred and not is_viewed), and unwatched reactions
     * (message_type = reaction and not is_viewed). Read text does not count,
     * and the auth user's own sent messages never count.
     */
    #[Test]
    public function list_combined_reports_unread_count_for_one_to_one(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $room = Room::factory()->between($alice, $bob)->create();

        $fromBob = ['sender_id' => $bob->id, 'receiver_id' => $alice->id, 'room_id' => $room->id];

        Chat::factory()->create($fromBob + ['status' => 'sent']);   // unread text ✓
        Chat::factory()->create($fromBob + ['status' => 'read']);   // read text ✗
        Chat::factory()->create($fromBob + ['status' => 'read', 'is_blurred' => true, 'is_viewed' => false]); // unopened media ✓
        Chat::factory()->create($fromBob + ['status' => 'read', 'message_type' => 'reaction', 'is_viewed' => false]); // unwatched reaction ✓
        Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id,
            'room_id' => $room->id, 'status' => 'sent',
        ]); // alice's own message ✗

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))->firstWhere('id', $bob->id);
        $this->assertNotNull($row);
        $this->assertSame(3, $row['unread_count']);
    }

    /**
     * The chat-list subtitle labels each conversation by what its last message
     * is AND its open/viewed state for this viewer: received-but-unopened media
     * reads "Sealed photo"/"Sealed video"; once opened it's "Photo"/"Video"; a
     * received reaction is "Reaction back" until watched, then "Reaction".
     * Here the message is received (bob → alice) so the state labels apply.
     *
     * @param  array<string, mixed>  $overrides  Last-message factory overrides.
     * @param  string  $expected  The subtitle the row should render.
     */
    #[Test]
    #[DataProvider('previewLabelCases')]
    public function list_combined_labels_last_message_by_type(array $overrides, string $expected): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $room = Room::factory()->between($alice, $bob)->create();

        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'room_id' => $room->id,
        ] + $overrides);

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))->firstWhere('id', $bob->id);
        $this->assertNotNull($row);
        $this->assertSame($expected, $row['last_message']);
    }

    /** Cases for the last-message subtitle label (received messages). */
    public static function previewLabelCases(): array
    {
        return [
            'new photo' => [['file' => 'x/photo.jpg', 'file_type' => 'image', 'text' => null], '🔒 Sealed photo'],
            'new video' => [['file' => 'x/clip.mp4', 'file_type' => 'video', 'text' => null], '🔒 Sealed video'],
            'opened photo' => [['file' => 'x/photo.jpg', 'file_type' => 'image', 'text' => null, 'is_viewed' => true], '📷 Photo'],
            'opened video' => [['file' => 'x/clip.mp4', 'file_type' => 'video', 'text' => null, 'is_viewed' => true], '🎬 Video'],
            'new reaction' => [['file' => 'x/reaction.mp4', 'message_type' => 'reaction', 'text' => null], '🤭 Reaction back'],
            'reaction viewed' => [['file' => 'x/reaction.mp4', 'message_type' => 'reaction', 'text' => null, 'is_viewed' => true], '🤭 Reaction'],
            'text' => [['text' => 'hello there'], 'hello there'],
            // A caption must not hide the media: a captioned sealed photo still
            // previews as a photo, so the list never leaks what the caption
            // says before the photo is opened.
            'captioned new photo' => [['file' => 'x/photo.jpg', 'file_type' => 'image', 'text' => 'look at this'], '🔒 Sealed photo'],
            'captioned opened video' => [['file' => 'x/clip.mp4', 'file_type' => 'video', 'text' => 'ha', 'is_viewed' => true], '🎬 Video'],
            'captioned reaction' => [['file' => 'x/reaction.mp4', 'message_type' => 'reaction', 'text' => 'lol'], '🤭 Reaction back'],
            // An attachment that is not a photo or video keeps its caption.
            'captioned other file' => [['file' => 'x/notes.pdf', 'file_type' => 'file', 'text' => 'the notes'], 'the notes'],
            'uncaptioned other file' => [['file' => 'x/notes.pdf', 'file_type' => 'file', 'text' => null], '📎 File attachment'],
        ];
    }

    /**
     * The viewer's own media says where it stands: sent, then opened by the
     * other person; the viewer's own reaction says so.
     *
     * @param  array<string, mixed>  $overrides  Last-message factory overrides.
     * @param  string  $expected  The subtitle the row should render.
     */
    #[Test]
    #[DataProvider('ownPreviewLabelCases')]
    public function list_combined_labels_own_sent_media_by_its_state(array $overrides, string $expected): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $room = Room::factory()->between($alice, $bob)->create();

        Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id,
        ] + $overrides);

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))->firstWhere('id', $bob->id);
        $this->assertNotNull($row);
        $this->assertSame($expected, $row['last_message']);
    }

    /** Cases for the subtitle of the viewer's own last message. */
    public static function ownPreviewLabelCases(): array
    {
        return [
            'photo not opened yet' => [['file' => 'x/photo.jpg', 'file_type' => 'image', 'text' => null], '📷 Photo sent'],
            'video not opened yet' => [['file' => 'x/clip.mp4', 'file_type' => 'video', 'text' => null], '🎬 Video sent'],
            'photo opened' => [['file' => 'x/photo.jpg', 'file_type' => 'image', 'text' => null, 'is_viewed' => true], '👀 Opened your photo'],
            'video opened' => [['file' => 'x/clip.mp4', 'file_type' => 'video', 'text' => null, 'is_viewed' => true], '👀 Opened your video'],
            'my reaction' => [['file' => 'x/reaction.mp4', 'message_type' => 'reaction', 'text' => null], '🤭 You reacted'],
            'my text' => [['text' => 'on my way'], 'on my way'],
        ];
    }

    /** Group media the viewer hasn't opened reads "Sealed photo" after who
     *  sent it; once a viewed per-member status row exists it reads "Photo";
     *  the viewer's own reads "Photo sent", with no name. */
    #[Test]
    public function list_combined_labels_group_media_by_view_state(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $bob->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $alice->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $bob->id]);

        $media = GroupMessage::factory()->withMedia()->create([
            'group_id' => $group->id, 'sender_id' => $bob->id,
        ]);

        // Unopened by alice → "Sealed photo", after who sent it.
        $name = $bob->first_name;
        $row = collect(
            $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->json('data.chats')
        )->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertSame("{$name}: 🔒 Sealed photo", $row['last_message']);

        // Alice has now viewed it → "Photo".
        GroupMessageUserStatus::create([
            'message_id' => $media->id, 'user_id' => $alice->id, 'is_viewed' => true,
        ]);
        $row = collect(
            $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->json('data.chats')
        )->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertSame("{$name}: 📷 Photo", $row['last_message']);

        // Alice's own message in the group carries no name.
        GroupMessage::factory()->withMedia()->create([
            'group_id' => $group->id, 'sender_id' => $alice->id, 'created_at' => now()->addMinute(),
        ]);
        $row = collect(
            $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->json('data.chats')
        )->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertSame('📷 Photo sent', $row['last_message']);
    }

    /**
     * The group unread count reuses the group's existing read model
     * (whereDoesntHave('reads')): messages from others the auth user has not
     * read count; once a GroupMessageRead row exists they do not, and the
     * user's own messages never count.
     */
    #[Test]
    public function list_combined_reports_unread_count_for_group(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $bob->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $alice->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $bob->id]);

        $m1 = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $bob->id]);
        GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $bob->id]);
        GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $alice->id]); // own ✗

        // Alice has already read one of Bob's messages.
        GroupMessageRead::firstOrCreate(['group_message_id' => $m1->id, 'user_id' => $alice->id]);

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))
            ->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertNotNull($row);
        $this->assertSame(1, $row['unread_count']); // only the unread one remains
    }

    /**
     * A group message the user has "read" (opened the thread) but whose media
     * is still sealed (unopened) must keep the group Unseen — the read receipt
     * alone should not clear a not-yet-opened media. Regression for the bug
     * where sealed group media dropped out of the Unseen count once the thread
     * was opened.
     */
    #[Test]
    public function list_combined_counts_a_group_message_with_unopened_media(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $bob->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $alice->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $bob->id]);

        // Bob sends media. Alice has opened the thread (a read receipt exists),
        // but has NOT opened the media — her status row is still sealed.
        $media = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $bob->id]);
        GroupMessageRead::firstOrCreate(['group_message_id' => $media->id, 'user_id' => $alice->id]);
        GroupMessageUserStatus::create([
            'message_id' => $media->id,
            'user_id' => $alice->id,
            'is_blurred' => true,
            'is_viewed' => false,
        ]);

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))
            ->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertNotNull($row);
        // Sealed media keeps it unseen even though the thread was read.
        $this->assertSame(1, $row['unread_count']);
    }

    /**
     * Once the media is opened (is_viewed, unblurred) and the thread read, the
     * group drops out of the Unseen count — the fix must not over-count.
     */
    #[Test]
    public function list_combined_clears_once_group_media_is_opened(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $bob->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $alice->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $bob->id]);

        $media = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $bob->id]);
        GroupMessageRead::firstOrCreate(['group_message_id' => $media->id, 'user_id' => $alice->id]);
        GroupMessageUserStatus::create([
            'message_id' => $media->id,
            'user_id' => $alice->id,
            'is_blurred' => false, // opened
            'is_viewed' => true,
        ]);

        $resp = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list');
        $resp->assertOk();

        $row = collect($resp->json('data.chats'))
            ->first(fn ($r) => $r['type'] === 'group' && $r['id'] === $group->id);
        $this->assertNotNull($row);
        $this->assertSame(0, $row['unread_count']);
    }

    /**
     * The app-icon badge counts CONVERSATIONS with anything unseen, not
     * messages: two unread messages from the same 1:1 partner count once, a
     * group with an unseen message adds one, and a fully-read conversation adds
     * nothing.
     */
    #[Test]
    public function unseen_conversation_count_counts_conversations_not_messages(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $carol = User::factory()->create();

        // Bob -> Alice: two unread messages = ONE unseen conversation.
        $roomBob = Room::factory()->between($alice, $bob)->create();
        Chat::factory()->count(2)->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id,
            'room_id' => $roomBob->id, 'status' => 'sent',
        ]);

        // Carol -> Alice: already read = NOT counted.
        $roomCarol = Room::factory()->between($alice, $carol)->create();
        Chat::factory()->create([
            'sender_id' => $carol->id, 'receiver_id' => $alice->id,
            'room_id' => $roomCarol->id, 'status' => 'read',
        ]);

        // A group with an unread message from Bob = ONE more.
        $group = Group::factory()->create(['created_by' => $bob->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $alice->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $bob->id]);
        GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $bob->id]);

        // 1 (Bob 1:1) + 1 (group) = 2; Carol (read) excluded.
        $count = app(ChatService::class)->unseenConversationCountForUser($alice->id);
        $this->assertSame(2, $count);
    }

    // -------- read receipts (Phase 1) --------

    /**
     * With read receipts on (default), opening a media message broadcasts the
     * "seen" signal AND persists the view.
     */
    #[Test]
    public function mark_viewed_broadcasts_seen_when_viewer_has_receipts_on(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create();
        $bob = User::factory()->create(['read_receipts' => true]);
        $room = Room::factory()->between($alice, $bob)->create();
        $chat = Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id,
            'is_blurred' => true, 'is_viewed' => false,
        ]);

        $this->actingAs($bob, 'api')->postJson("/api/auth/chat/mark-viewed/{$chat->id}")->assertOk();

        Event::assertDispatched(MessageReadEvent::class);
        $this->assertSame(1, (int) $chat->fresh()->is_viewed);
    }

    /**
     * The viewer's app holds the media closed until mark-viewed answers, so
     * the "seen" signal to the sender must not be part of that wait: the view
     * is saved and returned first, the signal goes out once the answer has
     * been sent (Laravel's defer).
     */
    #[Test]
    public function mark_viewed_sends_the_seen_signal_only_after_it_has_answered(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create();
        $bob = User::factory()->create(['read_receipts' => true]);
        $room = Room::factory()->between($alice, $bob)->create();
        $chat = Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id,
            'is_blurred' => true, 'is_viewed' => false,
        ]);

        $viewed = app(ChatService::class)->markAsViewed($chat->id, $bob->id);

        // The answer is ready: the view is saved, nothing was sent yet.
        $this->assertSame(1, (int) $viewed->is_viewed);
        Event::assertNotDispatched(MessageReadEvent::class);

        defer()->invoke();

        Event::assertDispatched(
            MessageReadEvent::class,
            fn (MessageReadEvent $event): bool => (int) $event->messageId === $chat->id
        );
    }

    /**
     * A send answers before it tells anyone: the message is saved and returned
     * first, the realtime signal and the push go out once the answer has been
     * sent (Laravel's defer), so the sender never waits for them.
     */
    #[Test]
    public function send_tells_the_friend_only_after_it_has_answered(): void
    {
        Event::fake([MessageSendEvent::class]);
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $this->actingAs($alice, 'api');

        $chat = app(ChatService::class)->send(new Request(['text' => 'hi']), $bob->id, $alice->id);

        // The answer is ready: the message is saved, nothing was sent yet.
        $this->assertDatabaseHas('chats', ['id' => $chat->id, 'text' => 'hi']);
        Event::assertNotDispatched(MessageSendEvent::class);

        defer()->invoke();

        Event::assertDispatched(MessageSendEvent::class);
    }

    /**
     * HARD CONSTRAINT: read receipts off must withhold the "seen" broadcast but
     * leave mark-viewed itself — the trigger for the patent silent recording —
     * running exactly as today (is_viewed set, is_blurred cleared).
     */
    #[Test]
    public function mark_viewed_withholds_seen_when_off_but_still_marks_viewed(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create();
        $bob = User::factory()->create(['read_receipts' => false]);
        $room = Room::factory()->between($alice, $bob)->create();
        $chat = Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id,
            'is_blurred' => true, 'is_viewed' => false,
        ]);

        $this->actingAs($bob, 'api')->postJson("/api/auth/chat/mark-viewed/{$chat->id}")->assertOk();

        Event::assertNotDispatched(MessageReadEvent::class);
        $fresh = $chat->fresh();
        $this->assertSame(1, (int) $fresh->is_viewed);
        $this->assertFalse((bool) $fresh->is_blurred);
    }

    /** Opening a conversation broadcasts text "seen" when the reader has receipts on. */
    #[Test]
    public function conversation_broadcasts_seen_on_text_read_when_on(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create(); // reader
        $bob = User::factory()->create();
        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'status' => 'sent',
        ]);

        $this->actingAs($alice, 'api')->getJson("/api/auth/chat/conversation/{$bob->id}")->assertOk();

        Event::assertDispatched(MessageReadEvent::class);
    }

    /** A reader with receipts off does not broadcast text "seen". */
    #[Test]
    public function conversation_withholds_seen_when_reader_off(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create(['read_receipts' => false]);
        $bob = User::factory()->create();
        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'status' => 'sent',
        ]);

        $this->actingAs($alice, 'api')->getJson("/api/auth/chat/conversation/{$bob->id}")->assertOk();

        Event::assertNotDispatched(MessageReadEvent::class);
    }

    /**
     * Marking a peer's messages seen (the in-chat "already present" path)
     * broadcasts MessageReadEvent so the sender's text double-check upgrades
     * live without a re-fetch. Reciprocal — withheld when the reader is off.
     */
    #[Test]
    public function seen_all_broadcasts_read_event_when_reader_on(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create(); // reader
        $bob = User::factory()->create();
        $room = Room::factory()->between($alice, $bob)->create();
        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'status' => 'sent',
        ]);

        $this->actingAs($alice, 'api')
            ->getJson("/api/auth/chat/seen/all/{$bob->id}")->assertOk();

        Event::assertDispatched(
            MessageReadEvent::class,
            fn (MessageReadEvent $e): bool => (int) $e->roomId === $room->id
                && (int) $e->userId === $alice->id,
        );
    }

    /** A reader with receipts off does not broadcast on mark-seen-all. */
    #[Test]
    public function seen_all_withholds_read_event_when_reader_off(): void
    {
        Event::fake([MessageReadEvent::class]);
        $alice = User::factory()->create(['read_receipts' => false]);
        $bob = User::factory()->create();
        Room::factory()->between($alice, $bob)->create();
        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'status' => 'sent',
        ]);

        $this->actingAs($alice, 'api')
            ->getJson("/api/auth/chat/seen/all/{$bob->id}")->assertOk();

        Event::assertNotDispatched(MessageReadEvent::class);
    }

    /** Fetch is reciprocal too: the reader being off masks my read → delivered. */
    #[Test]
    public function conversation_masks_read_status_when_reader_off(): void
    {
        $alice = User::factory()->create(['read_receipts' => false]); // reader, off
        $bob = User::factory()->create();
        // Bob's message that Alice already read (status read in the DB).
        Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'status' => 'read',
        ]);

        $res = $this->actingAs($bob, 'api')
            ->getJson("/api/auth/chat/conversation/{$alice->id}")
            ->assertOk();

        // Bob must not see that it was read: like WhatsApp it shows as
        // delivered (two grey ticks), and the read time is withheld.
        $this->assertSame('delivered', $res->json('data.chat.0.status'));
        $this->assertNull($res->json('data.chat.0.read_at'));
    }

    /** The read-receipts endpoint persists the preference and echoes it. */
    #[Test]
    public function read_receipts_endpoint_updates_preference(): void
    {
        $user = User::factory()->create(['read_receipts' => true]);

        $resp = $this->actingAs($user, 'api')
            ->putJson('/api/read-receipts', ['read_receipts' => false]);

        $resp->assertOk()->assertJsonPath('data.read_receipts', false);
        $this->assertFalse((bool) $user->fresh()->read_receipts);
    }

    // -------- conversation --------

    /** No auth → 401. */
    #[Test]
    public function conversation_requires_auth(): void
    {
        $other = User::factory()->create();
        $this->getJson("/api/auth/chat/conversation/{$other->id}")->assertStatus(401);
    }

    /**
     * Seed two messages — A→B and B→A — and fetch the conversation
     * from Alice's side. Both must appear in `data.chat`. A regression
     * that only returns "sent by me" or "received by me" would
     * collapse the conversation to one-sided.
     */
    #[Test]
    public function conversation_returns_messages_between_two_users(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();

        $aToB = Chat::factory()->create([
            'sender_id' => $alice->id,
            'receiver_id' => $bob->id,
            'text' => 'hi bob',
        ]);
        $bToA = Chat::factory()->create([
            'sender_id' => $bob->id,
            'receiver_id' => $alice->id,
            'text' => 'hi alice',
        ]);

        $resp = $this->actingAs($alice, 'api')->getJson("/api/auth/chat/conversation/{$bob->id}");
        $resp->assertOk();

        $ids = collect($resp->json('data.chat'))->pluck('id')->all();
        $this->assertContains($aToB->id, $ids);
        $this->assertContains($bToA->id, $ids);
    }

    // -------- room --------

    // -------- search --------

    // -------- seen --------

    /**
     * /seen/all/{sender} flips every message from `sender` to `me`
     * to status='read'. Used when the user opens a conversation —
     * one round trip clears the entire unread badge for that user.
     */
    #[Test]
    public function seen_all_marks_messages_from_sender_as_read(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $chat = Chat::factory()->create([
            'sender_id' => $bob->id,
            'receiver_id' => $alice->id,
            'status' => 'sent',
        ]);

        $resp = $this->actingAs($alice, 'api')->getJson("/api/auth/chat/seen/all/{$bob->id}");
        $resp->assertOk();
        $this->assertDatabaseHas('chats', ['id' => $chat->id, 'status' => 'read']);
    }

    /** /seen/all/{me} → success:false. */
    #[Test]
    public function seen_all_rejects_self(): void
    {
        $user = User::factory()->create();
        $resp = $this->actingAs($user, 'api')->getJson("/api/auth/chat/seen/all/{$user->id}");
        $resp->assertJsonPath('success', false);
    }

    /** No auth → 401. */
    #[Test]
    public function seen_all_requires_auth(): void
    {
        $other = User::factory()->create();
        $this->getJson("/api/auth/chat/seen/all/{$other->id}")->assertStatus(401);
    }

    // -------- delete chat --------

    /**
     * Deletes the entire conversation between two users. Room is
     * hard-deleted; chat rows can be either soft-deleted (Eloquent
     * SoftDeletes) or FK-cascaded depending on SQLite settings — we
     * assert "row is no longer live" rather than pinning either path.
     */
    #[Test]
    public function delete_chat_tears_down_the_conversation_and_the_room(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();

        // Seed the room between alice and bob explicitly so the controller's
        // user-pair lookup finds it (the ChatFactory's auto-created room is
        // between throwaway users, not alice/bob).
        $room = Room::factory()->between($alice, $bob)->create();
        $chat = Chat::factory()->create([
            'sender_id' => $alice->id,
            'receiver_id' => $bob->id,
            'room_id' => $room->id,
        ]);

        $resp = $this->actingAs($alice, 'api')->deleteJson("/api/auth/chat/delete/{$bob->id}");
        $resp->assertOk();
        $resp->assertJsonPath('success', true);

        // Room is hard-deleted; chat is either soft-deleted or FK-cascaded.
        $this->assertDatabaseMissing('rooms', ['id' => $room->id]);
        $this->assertDatabaseMissing('chats', [
            'id' => $chat->id,
            'deleted_at' => null,
        ]);
    }

    /**
     * The chat list must use the room the messages are in when the other
     * person started the chat (their id in the first seat), not open a
     * second, empty room: that one's id would reach the app and a delete.
     */
    #[Test]
    public function list_combined_reuses_the_room_the_other_person_started(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create(); // the higher id
        $room = Room::factory()->create(['user_one_id' => $bob->id, 'user_two_id' => $alice->id]);
        Chat::factory()->create([
            'sender_id' => $bob->id,
            'receiver_id' => $alice->id,
            'room_id' => $room->id,
        ]);

        $chats = $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->json('data.chats');

        $this->assertSame($room->id, collect($chats)->firstWhere('id', $bob->id)['room_id']);
        $this->assertSame(1, Room::whereIn('user_one_id', [$alice->id, $bob->id])
            ->whereIn('user_two_id', [$alice->id, $bob->id])->count());
    }

    /**
     * A pair left with two rooms by the old chat list (an empty one, older,
     * and the one holding the messages) loses both on delete, messages too.
     */
    #[Test]
    public function delete_chat_clears_every_room_between_the_pair(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();
        $empty = Room::factory()->between($alice, $bob)->create();
        $real = Room::factory()->create(['user_one_id' => $bob->id, 'user_two_id' => $alice->id]);
        $chat = Chat::factory()->create([
            'sender_id' => $bob->id,
            'receiver_id' => $alice->id,
            'room_id' => $real->id,
        ]);

        $this->actingAs($alice, 'api')->deleteJson("/api/auth/chat/delete/{$bob->id}")->assertOk();

        $this->assertDatabaseMissing('rooms', ['id' => $empty->id]);
        $this->assertDatabaseMissing('rooms', ['id' => $real->id]);
        $this->assertDatabaseMissing('chats', ['id' => $chat->id, 'deleted_at' => null]);
    }

    /**
     * Deleting a conversation that doesn't exist → code:404 in body.
     * No throw, no partial state mutation.
     */
    #[Test]
    public function delete_chat_returns_404_when_no_conversation_exists(): void
    {
        $alice = User::factory()->create();
        $bob = User::factory()->create();

        $resp = $this->actingAs($alice, 'api')->deleteJson("/api/auth/chat/delete/{$bob->id}");
        $resp->assertJsonPath('code', 404);
    }

    /** No auth → 401. */
    #[Test]
    public function delete_chat_requires_auth(): void
    {
        $other = User::factory()->create();
        $this->deleteJson("/api/auth/chat/delete/{$other->id}")->assertStatus(401);
    }

    // -------- delete single message --------

    /**
     * The validator on /delete/chat/messages requires
     * `exists:chats,id`. Bogus id → 422.
     */
    #[Test]
    public function delete_message_validates_message_exists(): void
    {
        $user = User::factory()->create();
        $resp = $this->actingAs($user, 'api')->deleteJson(
            '/api/auth/chat/delete/chat/messages',
            ['message_id' => 999999],
        );
        $resp->assertStatus(422);
    }

    /** No auth → 401. */
    #[Test]
    public function delete_message_requires_auth(): void
    {
        $this->deleteJson('/api/auth/chat/delete/chat/messages', ['message_id' => 1])
            ->assertStatus(401);
    }
}
