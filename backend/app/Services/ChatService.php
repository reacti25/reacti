<?php

namespace App\Services;

use App\Events\MessageDeletedEvent;
use App\Events\MessageDeliveredEvent;
use App\Events\MessageReactionEvent;
use App\Events\MessageReadEvent;
use App\Events\MessageSendEvent;
use App\Helpers\Helper;
use App\Http\Controllers\Api\Chat\ChatController;
use App\Models\Chat;
use App\Models\ChatMessageDeletion;
use App\Models\Group;
use App\Models\GroupMessage;
use App\Models\GroupMessageUserStatus;
use App\Models\Room;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Collection;
use Illuminate\Http\Request;
use Illuminate\Pagination\LengthAwarePaginator;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

use function Illuminate\Support\defer;

/**
 * Business logic for 1:1 (direct) chat messaging.
 *
 * Extracted from {@see ChatController} so the
 * controller only validates input, applies soft-failure guard clauses, and
 * shapes the JSON response. This service is central to the patent flow:
 * {@see ChatService::send()} stores media in `normal` messages with
 * `is_blurred=true`, and {@see ChatService::markAsViewed()} performs the
 * `mark-viewed` unblur that triggers the receiver's silent reaction
 * recording. All DB writes, Pusher broadcasts, and notification fan-out are
 * reproduced verbatim from the pre-refactor controller — no behaviour change.
 */
class ChatService
{
    /** Minutes after sending during which the sender may still edit a message. */
    private const EDIT_WINDOW_MINUTES = 10;

    /**
     * @param  BlockService  $blockService  Block-state queries.
     * @param  FriendService  $friends  The friends-only rule (`can_message`).
     * @param  OneTimeMediaService  $oneTimeMedia  Private storage and erasure of one-time media.
     * @param  ChatSettingsService  $chatSettings  Mute and "mark as unread" per chat.
     * @param  Notifier  $notifier  Every push, through the user's notification choices.
     */
    public function __construct(
        private readonly BlockService $blockService,
        private readonly OneTimeMediaService $oneTimeMedia,
        private readonly FriendService $friends,
        private readonly ChatSettingsService $chatSettings,
        private readonly Notifier $notifier,
        private readonly EmojiService $emojis,
    ) {}

    /**
     * Create and broadcast a message in a 1:1 chat.
     *
     * Finds or creates the {@see Room} between sender and receiver, uploads
     * any attached file via {@see Helper::fileUpload()}, and inserts a
     * `chats` row. Media messages with `message_type=normal` are stored with
     * `is_blurred=true` so the patent flow can trigger on the receiver side.
     *
     * Broadcasts:
     *   - `MessageSendEvent` always (live chat list update for both sides)
     *   - `MessageReactionEvent` only when `message_type=reaction`, carrying
     *     the running reaction count chained back via `reply_to_id`
     *
     * Also fans out Firebase push notifications to the receiver's registered
     * devices (best-effort; failures are logged not thrown by the Helper).
     *
     * The broadcasts and the push go out after the answer to the sender, so
     * the sender never waits for them.
     *
     * The caller is responsible for confirming the receiver exists and is
     * not the sender before invoking this method.
     *
     * @param  Request  $request  The incoming request (text, file, message_type, reply_to_id).
     * @param  int  $receiver_id  The user being messaged.
     * @param  int  $sender_id  The authenticated user's id.
     * @return Chat The created chat row, with relations eager-loaded.
     */
    public function send(Request $request, $receiver_id, $sender_id): Chat
    {
        // Find or create room
        $room = Room::where(function ($query) use ($receiver_id, $sender_id) {
            $query->where('user_one_id', $receiver_id)->where('user_two_id', $sender_id);
        })->orWhere(function ($query) use ($receiver_id, $sender_id) {
            $query->where('user_one_id', $sender_id)->where('user_two_id', $receiver_id);
        })->first();

        if (! $room) {
            $room = Room::create([
                'user_one_id' => $sender_id,
                'user_two_id' => $receiver_id,
            ]);
        }

        $messageType = $request->input('message_type', 'normal');
        $oneTime = $request->hasFile('file') && $this->isOneTimeSend($request, $messageType);

        $file = null;
        if ($oneTime) {
            // Private disk: no public URL, nothing for the CDN to keep.
            $file = $this->oneTimeMedia->store($request->file('file'));
        } elseif ($request->hasFile('file')) {
            $file = Helper::fileUpload($request->file('file'), 'chat', time().'_'.$request->file('file'));
        }

        // Determine blur status
        $isBlurred = false;

        // If it's a normal message with media, it should be blurred
        if ($messageType === 'normal' && $file) {
            $isBlurred = true;
        }

        $text = $request->text ?? '';

        if (! mb_check_encoding($text, 'UTF-8')) {
            $text = mb_convert_encoding($text, 'UTF-8', 'UTF-8');
        }

        $chat = Chat::create([
            'sender_id' => $sender_id,
            'receiver_id' => $receiver_id,
            'text' => $text,
            'file' => $file,
            'room_id' => $room->id,
            'status' => 'sent',
            'is_blurred' => $isBlurred,
            'is_viewed' => false,
            'message_type' => $messageType,
            'reply_to_id' => $request->reply_to_id, // New
            'one_time' => $oneTime,
            // Only a reaction has a place in its media's timeline.
            'media_offset_ms' => $messageType === 'reaction' ? $request->input('media_offset_ms') : null,
        ]);

        // $chat->load([
        //     'sender:id,first_name,last_name,avatar,last_activity_at',
        //     'receiver:id,first_name,last_name,avatar,last_activity_at',
        //     'room:id,user_one_id,user_two_id',
        //     'replyTo.sender:id,first_name,last_name,avatar',
        // ]);

        $chat->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'receiver:id,first_name,last_name,avatar,last_activity_at',
            'room:id,user_one_id,user_two_id',
            'replyTo.sender:id,first_name,last_name,avatar',
            'replyTo.parentReply:id,text,file',
        ]);

        // Answer the sender first, tell everyone else right after: the two
        // realtime sends and the push took about 1.5 s of a 1.7 s send in
        // production, and the sender's message showed as "sending" all that
        // time. This runs once the answer has gone out (Laravel's defer).
        defer(function () use ($chat, $messageType, $sender_id, $receiver_id, $oneTime, $file, $text, $room) {
            // The message is already persisted above; a realtime fan-out failure
            // must never fail the send (an uncaught throw would 500 the request and
            // make the sender's client drop its optimistic message — see
            // GroupMessageService::sendMessage for the full rationale). Log and go on.
            try {
                broadcast(new MessageSendEvent($chat))->toOthers();
            } catch (\Throwable $e) {
                Log::error('MessageSendEvent broadcast failed', [
                    'message_id' => $chat->id,
                    'room_id' => $chat->room_id,
                    'error' => $e->getMessage(),
                ]);
            }

            // For reaction-type messages (the patent flow's silent video reply),
            // also fire a dedicated MessageReactionEvent. This lets a sender's
            // client surface a "your message got a reaction" indicator without
            // re-parsing every MessageSendEvent. The reaction count is the total
            // reactions chained back to the original message via reply_to_id.
            if ($messageType === 'reaction' && $chat->reply_to_id) {
                $reactionCount = Chat::where('reply_to_id', $chat->reply_to_id)
                    ->where('message_type', 'reaction')
                    ->count();

                try {
                    broadcast(new MessageReactionEvent(
                        chatId: $chat->id,
                        roomId: $chat->room_id,
                        userId: $sender_id,
                        // A one-time reaction has no public path to announce.
                        reaction: $oneTime ? null : $chat->file,
                        reactionCounts: $reactionCount,
                    ))->toOthers();
                } catch (\Throwable $e) {
                    Log::error('MessageReactionEvent broadcast failed', [
                        'message_id' => $chat->id,
                        'room_id' => $chat->room_id,
                        'error' => $e->getMessage(),
                    ]);
                }
            }

            // ========== NOTIFICATION PART ==========
            $receiver = User::find($receiver_id);
            if ($receiver && $receiver->firebaseTokens) {
                $sender = Auth::guard('api')->user();
                $senderName = trim($sender->first_name.' '.$sender->last_name);
                $isReaction = $messageType === 'reaction';

                // Message preview create. A reaction names the moment; nothing
                // ever mentions a camera or a recording, and no face is shown.
                $messagePreview = '';
                if ($isReaction) {
                    $messagePreview = $sender->first_name."'s reaction is back";
                } elseif ($file) {
                    // File type detect
                    $extension = pathinfo($file, PATHINFO_EXTENSION);
                    $imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'webp'];
                    $videoExtensions = ['mp4', 'mov', 'avi', 'mkv'];

                    if (in_array(strtolower($extension), $imageExtensions)) {
                        $messagePreview = '📷 Photo';
                    } elseif (in_array(strtolower($extension), $videoExtensions)) {
                        $messagePreview = '🎥 Video';
                    } else {
                        $messagePreview = '📎 File';
                    }
                } else {
                    $messagePreview = Str::limit($text, 50);
                }

                $senderAvatar = Auth::guard('api')->user()->avatar ?? config('settings.logo');
                $notifyData = [
                    'title' => $senderName,
                    'body' => $messagePreview,
                    'icon' => $senderAvatar,
                    // Deep-link routing (all strings, per FCM). On tap the receiver
                    // opens the 1:1 chat with the SENDER, so the peer id is the sender.
                    'data' => [
                        'type' => 'chat_1to1',
                        'id' => (string) $sender_id,
                        'roomId' => (string) $room->id,
                        'name' => (string) $senderName,
                        'image' => (string) $senderAvatar,
                        // Tapping opens the chat at this exact message.
                        'messageId' => (string) $chat->id,
                    ],
                ];

                $badge = $this->unseenConversationCountForUser($receiver_id);
                // Their switches, preview and a mute of this chat (keyed by the
                // sender, as the receiver sees it) decide whether it goes out.
                $this->notifier->notify(
                    $receiver,
                    $isReaction ? 'reactions' : 'messages',
                    $notifyData,
                    'single',
                    (int) $sender_id,
                    badge: $badge,
                );
            }
        }, always: true);

        return $chat;
    }

    /**
     * Whether an upload must be stored as one-time media.
     *
     * A photo or video is one-time when its sender asked for it. A reaction is
     * one-time when the media it reacts to is: the person who recorded it never
     * chooses, so an old app's reaction to a one-timer is still protected.
     *
     * @param  Request  $request  The send request (`one_time`, `reply_to_id`).
     * @param  string  $messageType  `normal` or `reaction`.
     */
    private function isOneTimeSend(Request $request, string $messageType): bool
    {
        if ($messageType === 'reaction') {
            return (bool) Chat::where('id', $request->reply_to_id)->value('one_time');
        }

        return $request->boolean('one_time');
    }

    /**
     * Forward a message's text/media into a 1:1 chat with [$receiverId].
     *
     * Reuses the original message's stored file path (no re-upload), stamps
     * `forwarded_from` with the original author, and — like a normal send —
     * seals forwarded media (`is_blurred`) so it still drives the patent
     * reaction flow, broadcasts `MessageSendEvent`, and pushes to the
     * recipient. The message is always stored as `normal` (a forwarded clip is
     * ordinary media, not a reaction).
     *
     * @param  int  $receiverId  The user being forwarded to.
     * @param  User  $authUser  The user doing the forwarding.
     * @param  string|null  $text  The original message text.
     * @param  string|null  $file  The original stored file path (or null).
     * @param  int|null  $forwardedFrom  The original author's id.
     * @return Chat The created forwarded message.
     */
    public function forwardToUser(int $receiverId, User $authUser, ?string $text, ?string $file, ?int $forwardedFrom): Chat
    {
        $senderId = $authUser->id;

        // Find or create the room (same lookup as send()).
        $room = Room::where(function ($query) use ($receiverId, $senderId) {
            $query->where('user_one_id', $receiverId)->where('user_two_id', $senderId);
        })->orWhere(function ($query) use ($receiverId, $senderId) {
            $query->where('user_one_id', $senderId)->where('user_two_id', $receiverId);
        })->first();

        if (! $room) {
            $room = Room::create([
                'user_one_id' => $senderId,
                'user_two_id' => $receiverId,
            ]);
        }

        // Forwarded media stays sealed for the recipient (patent flow).
        $isBlurred = $file !== null;

        $safeText = $text ?? '';
        if (! mb_check_encoding($safeText, 'UTF-8')) {
            $safeText = mb_convert_encoding($safeText, 'UTF-8', 'UTF-8');
        }

        $chat = Chat::create([
            'sender_id' => $senderId,
            'receiver_id' => $receiverId,
            'forwarded_from' => $forwardedFrom,
            'text' => $safeText,
            'file' => $file,
            'room_id' => $room->id,
            'status' => 'sent',
            'is_blurred' => $isBlurred,
            'is_viewed' => false,
            'message_type' => 'normal',
        ]);

        $chat->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'receiver:id,first_name,last_name,avatar,last_activity_at',
            'room:id,user_one_id,user_two_id',
        ]);

        // Persisted already — a realtime fan-out failure must not fail forward.
        try {
            broadcast(new MessageSendEvent($chat))->toOthers();
        } catch (\Throwable $e) {
            Log::error('MessageSendEvent (forward) broadcast failed', [
                'message_id' => $chat->id,
                'room_id' => $chat->room_id,
                'error' => $e->getMessage(),
            ]);
        }

        // Best-effort push to the recipient (mirrors send()). The token
        // relation is always a Collection, so a plain null-check on the user is
        // enough; sendToUser() no-ops when there are no tokens.
        $receiver = User::find($receiverId);
        if ($receiver) {
            $senderName = trim($authUser->first_name.' '.$authUser->last_name);
            $preview = $file ? '📎 Forwarded media' : Str::limit($safeText, 50);
            $senderAvatar = $authUser->avatar ?? config('settings.logo');
            $notifyData = [
                'title' => $senderName,
                'body' => $preview,
                'icon' => $senderAvatar,
                'data' => [
                    'type' => 'chat_1to1',
                    'id' => (string) $senderId,
                    'roomId' => (string) $room->id,
                    'name' => (string) $senderName,
                    'image' => (string) $senderAvatar,
                    'messageId' => (string) $chat->id,
                ],
            ];
            $badge = $this->unseenConversationCountForUser($receiverId);
            $this->notifier->notify($receiver, 'messages', $notifyData, 'single', (int) $senderId, badge: $badge);
        }

        return $chat;
    }

    /**
     * Mark a media message as viewed (unblur it for the receiver).
     *
     * Second leg of the patent flow — invoked when the receiver taps the
     * blurred preview. Flips `is_blurred=false` and `is_viewed=true` on the
     * chat row, then broadcasts `MessageReadEvent($room_id, $viewer_id)` so
     * the sender's client can swap a "sent" indicator for "viewed" without
     * polling.
     *
     * The lookup is scoped by `receiver_id = current user`, so a third party
     * who guesses a message id cannot forge a viewed indicator — in that
     * case `null` is returned and the caller responds with a 404 envelope.
     *
     * @param  int  $message_id  The chat row id to mark viewed.
     * @param  int  $user_id  The authenticated user's id.
     * @return Chat|null The updated chat row, or null when not found / not addressed to the user.
     */
    public function markAsViewed($message_id, $user_id): ?Chat
    {
        $chat = Chat::where('id', $message_id)
            ->where('receiver_id', $user_id)
            ->first();

        if (! $chat) {
            return null;
        }

        // Mark as viewed (unblur). Also stamp read_at once so a media message's
        // exact "Seen" time is available — first view wins, and this rides the
        // existing write so the patent trigger/broadcast are untouched.
        // one_time_opened_at rides the same write: for one-time media it
        // starts the window after which the file can no longer be fetched (for
        // a one-time reaction, the moment the original sender pressed play).
        $chat->update([
            'is_viewed' => true,
            'is_blurred' => false,
            'read_at' => $chat->read_at ?? now(),
            'one_time_opened_at' => $chat->one_time ? ($chat->one_time_opened_at ?? now()) : null,
        ]);

        // Notify the sender (and anyone else listening on the room) that the
        // message has been viewed. The patent-flow client uses this to swap
        // the "sent" indicator for "viewed" without polling. The view is
        // already persisted, so a broadcast failure must not fail the call —
        // otherwise the client treats mark-viewed as failed and the silent
        // reaction recording never fires.
        //
        // Read-receipts gating is reciprocal: withhold this "seen" signal when
        // the viewer has read receipts off. ONLY the broadcast is gated — the
        // is_viewed/is_blurred write above and the patent reaction trigger run
        // exactly as before, regardless of the toggle.
        //
        // Sent after the answer has gone out, not before it: the viewer's app
        // holds the media closed until this call answers, and the signal to
        // the sender took about 300 ms of that wait in production (10 to 45
        // ms for every other call). The sender sees "seen" the same instant
        // later; the viewer no longer waits for it.
        if ($this->readReceiptsEnabled($user_id)) {
            defer(function () use ($chat, $user_id) {
                try {
                    // Carry the specific message id so the sender greens only THIS
                    // reaction's dot (per-message), not every reaction in the room.
                    broadcast(new MessageReadEvent($chat->room_id, $user_id, $chat->id))->toOthers();
                } catch (\Throwable $e) {
                    Log::error('MessageReadEvent broadcast failed', [
                        'room_id' => $chat->room_id,
                        'viewer_id' => $user_id,
                        'error' => $e->getMessage(),
                    ]);
                }
            }, always: true);
        }

        return $chat;
    }

    /**
     * Whether a user currently has read receipts enabled.
     *
     * Reads the raw column (bypassing casts) and treats a missing/null value
     * as enabled, so existing rows keep today's behaviour.
     *
     * @param  int  $userId  The user whose preference to check.
     * @return bool True when the "seen" signal may be broadcast for this user.
     */
    private function readReceiptsEnabled($userId): bool
    {
        return (bool) (User::whereKey($userId)->value('read_receipts') ?? true);
    }

    /**
     * Build the full conversation payload between the auth user and another user.
     *
     * Marks the other user's messages as read, finds or creates the
     * {@see Room}, and returns the messages. Each message is tagged with
     * `is_my_text` and a `should_show_blur` flag — true only for media the
     * auth user has received but not yet viewed, which drives the patent blur
     * placeholder. Also reports mutual block status.
     *
     * Two modes, mirroring {@see GroupMessageService::getMessages()}:
     *  - **cursor** (app opts in with $limit): the newest $limit messages
     *    (id desc); $before=<id> fetches the next older page; `has_more` is
     *    computed from one extra row. `chat` is a plain Collection.
     *  - **full** (default, $limit null): the whole conversation oldest-first
     *    as today — UNCHANGED shape (`chat` stays a paginator) so the live app
     *    and the admin panel are untouched.
     *
     * @param  int  $receiver_id  The other participant.
     * @param  int  $sender_id  The authenticated user's id.
     * @param  int|null  $limit  Cursor page size (1..100); null → full mode.
     * @param  int|null  $before  Cursor: only messages with id < this (older page).
     * @return array receiver, sender, room, chat, mode, has_more, before, limit,
     *               and block flags.
     */
    public function conversation($receiver_id, $sender_id, ?int $limit = null, ?int $before = null): array
    {
        $isCursor = $limit !== null;
        $hasBefore = $before !== null;

        // Mark the peer's messages read only on the initial open — NOT when
        // paging to older history (a load-older request carries $before), so
        // scrolling up never re-marks or re-broadcasts.
        $markedRead = 0;
        if (! $hasBefore) {
            // One-time exchanges past their time go before the thread is read,
            // so a phone that never reported "done" cannot keep one alive.
            $this->oneTimeMedia->sweep([(int) $sender_id, (int) $receiver_id]);

            // Opening the chat clears a "mark as unread" dot.
            $this->chatSettings->clearUnread((int) $sender_id, 'single', (int) $receiver_id);

            // Stamp read_at once (first read wins) — whereNull keeps the
            // original seen time and makes $markedRead count only genuinely new
            // reads, so the "seen" broadcast below fires only when something
            // actually transitioned.
            $markedRead = Chat::where('receiver_id', $sender_id)
                ->where('sender_id', $receiver_id)
                ->whereNull('read_at')
                ->update(['status' => 'read', 'read_at' => now()]);
        }

        // Wrap the two-direction match in ONE group so a later top-level
        // condition (the cursor `id < before`) ANDs against the whole pair —
        // without the wrapper, `(dirA) OR (dirB) AND id < before` parses as
        // `dirA OR (dirB AND id < before)` and leaks the unfiltered direction.
        $base = Chat::query()
            ->where(function ($outer) use ($receiver_id, $sender_id) {
                $outer->where(function ($query) use ($receiver_id, $sender_id) {
                    $query->where('sender_id', $sender_id)->where('receiver_id', $receiver_id);
                })->orWhere(function ($query) use ($receiver_id, $sender_id) {
                    $query->where('sender_id', $receiver_id)->where('receiver_id', $sender_id);
                });
            })
            // Hide messages the viewer has "deleted for me".
            ->whereDoesntHave('deletions', function ($q) use ($sender_id) {
                $q->where('user_id', $sender_id);
            })
            ->with([
                'sender:id,first_name,last_name,avatar,last_activity_at',
                'receiver:id,first_name,last_name,avatar,last_activity_at',
                'room:id,user_one_id,user_two_id',
                'replyTo.sender:id,first_name,last_name,avatar',
                'replyTo.parentReply:id,text,file',
            ]);

        if ($isCursor) {
            // Newest $limit messages, id desc; $before pages older. One extra
            // row tells us has_more, then is dropped. id is a stable cursor.
            $clamped = max(1, min($limit, 100));
            $query = $base->orderBy('id', 'desc');
            if ($hasBefore) {
                $query->where('id', '<', $before);
            }
            $rows = $query->limit($clamped + 1)->get();
            $hasMore = $rows->count() > $clamped;
            $messages = $rows->take($clamped)->values(); // newest-first
            $paginator = null;
            $mode = 'cursor';
        } else {
            // Full-thread mode (default): whole conversation, oldest-first,
            // paginator preserved so the admin panel / old app shape is unchanged.
            $paginator = $base->orderBy('created_at')->paginate(100000);
            $messages = $paginator->getCollection();
            $hasMore = false;
            $mode = 'full';
        }

        // Reciprocal read receipts: if the OTHER party has them off, don't reveal
        // that they read my messages (the live broadcast is already withheld;
        // this closes the same leak on fetch). Like WhatsApp, a read message then
        // shows as delivered (two grey ticks), and its read time is withheld.
        $readerReceiptsOn = $this->readReceiptsEnabled($receiver_id);

        // Transform messages (mutates the underlying collection in both modes).
        $messages->transform(function ($message) use ($sender_id, $readerReceiptsOn) {
            $message->is_my_text = $message->sender_id === $sender_id;
            if ($message->is_my_text && ! $readerReceiptsOn && $message->status === 'read') {
                $message->status = 'delivered';
                $message->read_at = null;
            }
            $message->should_show_blur = false;
            if ($message->receiver_id === $sender_id && $message->is_blurred && ! $message->is_viewed) {
                $message->should_show_blur = true;
            }

            return $message;
        });

        // Get or create room
        $room = Room::where(function ($query) use ($receiver_id, $sender_id) {
            $query->where('user_one_id', $receiver_id)->where('user_two_id', $sender_id);
        })->orWhere(function ($query) use ($receiver_id, $sender_id) {
            $query->where('user_one_id', $sender_id)->where('user_two_id', $receiver_id);
        })->first();

        if (! $room) {
            $room = Room::create([
                'user_one_id' => $sender_id,
                'user_two_id' => $receiver_id,
            ]);
        }

        // Text "seen": when the reader opens the conversation and messages were
        // actually marked read, tell the sender. This is what gives text-only
        // chats a double-check (mark-viewed only fires for media). Reciprocal —
        // withheld when the reader has read receipts off. Separate from the
        // patent mark-viewed/reaction path; a broadcast failure is non-fatal.
        if ($markedRead > 0 && $this->readReceiptsEnabled($sender_id)) {
            try {
                broadcast(new MessageReadEvent($room->id, $sender_id))->toOthers();
            } catch (\Throwable $e) {
                Log::error('MessageReadEvent (conversation) broadcast failed', [
                    'room_id' => $room->id,
                    'viewer_id' => $sender_id,
                    'error' => $e->getMessage(),
                ]);
            }
        }

        // Check if sender is blocked by receiver (a block in either direction)
        $is_blocked = $this->blockService->blockExistsBetween($sender_id, $receiver_id);

        // Check if sender has blocked the receiver
        $block_by_me = $this->blockService->hasBlocked($sender_id, $receiver_id);

        $data = [
            // last_activity_at stays in the shape but empty: last seen goes
            // through /presence, which applies the privacy setting.
            'receiver' => User::select('id', 'first_name', 'last_name', 'avatar', DB::raw('NULL as last_activity_at'))
                ->where('id', $receiver_id)
                ->first(),
            'sender' => User::select('id', 'first_name', 'last_name', 'avatar', DB::raw('NULL as last_activity_at'))
                ->where('id', $sender_id)
                ->first(),
            'room' => $room,
            // Full mode keeps the paginator (admin panel / old app read this);
            // cursor mode returns the plain newest-first Collection.
            'chat' => $isCursor ? $messages : $paginator,
            'mode' => $mode,
            'has_more' => $hasMore,
            'before' => $hasBefore ? $before : null,
            'limit' => $isCursor ? $clamped : null,
            'is_blocked' => $is_blocked,
            'block_by_me' => $block_by_me,
            // False once the two are no longer friends (or a block exists):
            // the app then shows the chat read only, since sends are refused.
            'can_message' => $this->friends->canMessage($sender_id, (int) $receiver_id),
        ];

        return $data;
    }

    /**
     * Mark every message from a given sender to the auth user as read.
     *
     * The caller is responsible for confirming the other user exists and is
     * not the auth user before invoking this method.
     *
     * @param  int  $receiver_id  The other user whose messages (sent to the
     *                            auth user) get marked read.
     * @param  int  $sender_id  The authenticated user's id.
     * @return int The number of `chats` rows updated.
     */
    public function seenAll($receiver_id, $sender_id): int
    {
        // Stamp read_at once (first read wins); $marked counts only new reads.
        $marked = Chat::where('receiver_id', $sender_id)->where('sender_id', $receiver_id)
            ->whereNull('read_at')
            ->update(['status' => 'read', 'read_at' => now()]);

        // Live text double-check: tell the sender their messages were read even
        // when the reader is already sitting in the chat — the conversation
        // fetch only marks read on open, so a message arriving via push while
        // the reader is present would otherwise never upgrade the sender's tick
        // until a re-fetch. Reciprocal — withheld when the reader has receipts
        // off. Non-fatal on broadcast failure. Separate from the mark-viewed
        // patent path (this is text status only).
        if ($marked > 0 && $this->readReceiptsEnabled($sender_id)) {
            $room = Room::where(function ($query) use ($receiver_id, $sender_id) {
                $query->where('user_one_id', $receiver_id)->where('user_two_id', $sender_id);
            })->orWhere(function ($query) use ($receiver_id, $sender_id) {
                $query->where('user_one_id', $sender_id)->where('user_two_id', $receiver_id);
            })->first();

            if ($room) {
                try {
                    broadcast(new MessageReadEvent($room->id, $sender_id))->toOthers();
                } catch (\Throwable $e) {
                    Log::error('MessageReadEvent (seenAll) broadcast failed', [
                        'room_id' => $room->id,
                        'viewer_id' => $sender_id,
                        'error' => $e->getMessage(),
                    ]);
                }
            }
        }

        return $marked;
    }

    /**
     * Delete the entire conversation with another user.
     *
     * Soft-deletes every message in every room the two share, deletes the
     * rooms, then removes the messages' media files from the server. Every
     * room, not the first: the chat list used to open a second, empty room
     * when the other person had started the chat (see [roomsBetween]), and
     * deleting only that one left the conversation in place. Returns `false`
     * when no room exists between the two users so the caller can respond
     * with a 404 envelope.
     *
     * @param  int  $receiver_id  The other participant.
     * @param  int  $sender_id  The authenticated user's id.
     * @return bool True when a conversation was deleted, false when none exists.
     */
    public function deleteChat($receiver_id, $sender_id): bool
    {
        $rooms = $this->roomsBetween((int) $receiver_id, (int) $sender_id)->get();

        if ($rooms->isEmpty()) {
            return false;
        }

        // The conversation is gone for both people, so its media goes too:
        // collect the files first, delete them only once the rows are gone.
        // Whole rows, not ->get(['file', 'thumbnail']): production's chats
        // table has no thumbnail column, and naming it fails on MySQL.
        $roomIds = $rooms->pluck('id');
        $media = Chat::whereIn('room_id', $roomIds)->get();

        // Soft delete all messages in these rooms
        Chat::whereIn('room_id', $roomIds)->delete();

        Room::whereIn('id', $roomIds)->delete();

        Helper::deleteFiles($media->flatMap(fn ($chat) => [$chat->file, $chat->thumbnail]));

        return true;
    }

    /**
     * The rooms between users [$a] and [$b], in either seat order, oldest
     * first. A pair should have one; older data can hold two (see
     * [deleteChat]).
     *
     * @param  int  $a  One participant.
     * @param  int  $b  The other participant.
     * @return Builder<Room>
     */
    private function roomsBetween(int $a, int $b): Builder
    {
        return Room::where(function ($query) use ($a, $b) {
            $query->where('user_one_id', $a)->where('user_two_id', $b);
        })->orWhere(function ($query) use ($a, $b) {
            $query->where('user_one_id', $b)->where('user_two_id', $a);
        })->orderBy('id');
    }

    /**
     * Delete a single chat message (soft-delete on the `chats` row) and its
     * media file.
     *
     * Only the sender may delete a message for everyone; anyone else (the
     * receiver included, who has "delete for me") gets a `0` result so the
     * caller responds with a 404 envelope. On a successful delete, broadcasts `MessageDeletedEvent
     * ($chatId, $roomId, 'for_everyone')` so listening clients can remove
     * the row from their conversation view without polling.
     *
     * @param  int  $message_id  The chat row to delete.
     * @param  User  $authUser  The authenticated user.
     * @return array{0: int, 1: Chat|null} [deleted-count, the resolved chat row].
     */
    public function deleteMessage($message_id, User $authUser): array
    {
        // Capture the room before deletion so we can broadcast on it.
        $chat = Chat::where('id', $message_id)
            ->where('sender_id', $authUser->id)
            ->first();

        $deleted = $chat ? $chat->delete() : 0;

        if ($deleted) {
            // Deleted for everyone: nobody can see it any more, so the photo
            // or video leaves the server too ("delete for me" never reaches here).
            Helper::deleteFiles([$chat->file, $chat->thumbnail]);

            broadcast(new MessageDeletedEvent(
                chatId: $chat->id,
                roomId: $chat->room_id,
                deleteType: 'for_everyone',
            ))->toOthers();
        }

        return [$deleted, $chat];
    }

    /**
     * Edit the text of the auth user's own 1:1 message, within the window.
     *
     * Only the sender may edit, only within {@see self::EDIT_WINDOW_MINUTES}
     * minutes of sending, and reaction clips (which have no editable body) are
     * refused. On success the text is replaced, `edited_at` is stamped, and the
     * message is returned with its relations loaded for {@see ChatResource}.
     * Peers pick up the edit on their next conversation fetch (no broadcast).
     *
     * @param  int  $message_id  The chat row to edit.
     * @param  string  $text  The new message text.
     * @param  User  $authUser  The authenticated user (must be the sender).
     * @return Chat|string The updated message, or a failure reason:
     *                     `'not_found'` (missing / not owner / reaction) or
     *                     `'expired'` (past the edit window).
     */
    public function editMessage(int $message_id, string $text, User $authUser): Chat|string
    {
        $chat = Chat::where('id', $message_id)
            ->where('sender_id', $authUser->id)
            ->first();

        // Missing, not the sender's, or a reaction clip (no editable text).
        if (! $chat || $chat->message_type === 'reaction') {
            return 'not_found';
        }

        if ($chat->created_at->lt(now()->subMinutes(self::EDIT_WINDOW_MINUTES))) {
            return 'expired';
        }

        $chat->text = $text;
        $chat->edited_at = now();
        $chat->save();

        // ChatResource reads sender/receiver/room unconditionally, so load them.
        $chat->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'receiver:id,first_name,last_name,avatar,last_activity_at',
            'room:id,user_one_id,user_two_id',
            'replyTo.sender:id,first_name,last_name,avatar',
            'replyTo.parentReply:id,text,file',
        ]);

        return $chat;
    }

    /**
     * Hide a message for the auth user only ("delete for me").
     *
     * Records a per-user deletion so the message is excluded from this user's
     * fetches — on every device — while it remains intact for the other party.
     * The caller must be a participant (sender or receiver) of the message.
     *
     * @param  int  $message_id  The chat row to hide.
     * @param  User  $authUser  The authenticated user.
     * @return bool True when the message existed and was hidden.
     */
    public function deleteForMe(int $message_id, User $authUser): bool
    {
        $chat = Chat::where('id', $message_id)
            ->where(function ($query) use ($authUser) {
                $query->where('sender_id', $authUser->id)->orWhere('receiver_id', $authUser->id);
            })
            ->first();

        if (! $chat) {
            return false;
        }

        ChatMessageDeletion::firstOrCreate([
            'chat_id' => $chat->id,
            'user_id' => $authUser->id,
        ]);

        return true;
    }

    /**
     * Build the unified chat list of 1:1 conversations and groups.
     *
     * Collects users the auth user has exchanged messages with plus all
     * groups they belong to, attaches each entry's last message and
     * metadata, merges and sorts the two sets by last-message time, and
     * paginates the result manually.
     *
     * @param  Request  $request  The incoming request (used for the paginator path/query).
     * @param  User  $authUser  The authenticated user.
     * @param  string|null  $keyword  Optional keyword filter.
     * @param  int|null  $perPage  Page size (default 10).
     * @return LengthAwarePaginator The paginated combined chat list.
     */
    /**
     * Count the auth user's unseen messages in each 1:1 conversation, in one
     * query for the whole chat list.
     *
     * "Unseen" folds the three Reacti signals into one count, reusing the
     * existing per-message state (no parallel tracking): unread text
     * (`status != read`), unopened media (`is_blurred` and not `is_viewed`),
     * and unwatched reactions (`message_type = reaction` and not `is_viewed`).
     * A row matching several branches is counted once.
     *
     * @param  int  $authUserId  The viewer.
     * @return array<int, int> Unseen messages by partner (sender) id; a partner with none is absent.
     */
    private function unreadCountsByPartner(int $authUserId): array
    {
        return Chat::where('receiver_id', $authUserId)
            ->where(function ($q) {
                $q->where('status', '!=', 'read')
                    ->orWhere(function ($q2) {
                        $q2->where('is_blurred', true)->where('is_viewed', false);
                    })
                    ->orWhere(function ($q2) {
                        $q2->where('message_type', 'reaction')->where('is_viewed', false);
                    });
            })
            ->groupBy('sender_id')
            ->selectRaw('sender_id, count(*) as unread')
            ->pluck('unread', 'sender_id')
            ->map(fn ($count) => (int) $count)
            ->all();
    }

    /**
     * Count the auth user's unseen messages in each of the given groups, in
     * one query for the whole chat list.
     *
     * Counts a message from another member when EITHER it is unread (no
     * `reads` row for this user — the same predicate
     * {@see GroupMessageService::markAsRead()} uses) OR it is still-sealed media
     * for this user (`messageStatus` is_blurred and not is_viewed). The latter
     * is why a group with unopened media stays "Unseen" even after the thread
     * has been opened — mirroring the 1:1 count. The user's own messages never
     * count.
     *
     * @param  int  $authUserId  The viewer.
     * @param  array<int, int>  $groupIds  The groups to count within.
     * @return array<int, int> Unseen messages by group id; a group with none is absent.
     */
    private function unreadCountsByGroup(int $authUserId, array $groupIds): array
    {
        return GroupMessage::whereIn('group_id', $groupIds)
            ->where('sender_id', '!=', $authUserId)
            ->where(function ($q) use ($authUserId) {
                // Unread text: no read receipt from this user. OR unopened media:
                // the per-user status row is still sealed (is_blurred, not
                // is_viewed) — so a group with sealed media stays "Unseen" even
                // after the thread has been opened, matching the 1:1 count.
                $q->whereDoesntHave('reads', function ($r) use ($authUserId) {
                    $r->where('user_id', $authUserId);
                })->orWhereHas('messageStatus', function ($s) use ($authUserId) {
                    $s->where('user_id', $authUserId)
                        ->where('is_blurred', true)
                        ->where('is_viewed', false);
                });
            })
            ->groupBy('group_id')
            ->selectRaw('group_id, count(*) as unread')
            ->pluck('unread', 'group_id')
            ->map(fn ($count) => (int) $count)
            ->all();
    }

    /**
     * The room $userId shares with each person, by that person's id: the
     * oldest room of a pair, the same pick as the first of [roomsBetween].
     *
     * @param  int  $userId  The viewer.
     * @return array<int, Room>
     */
    private function roomsByPartner(int $userId): array
    {
        $rooms = [];
        $mine = Room::where('user_one_id', $userId)->orWhere('user_two_id', $userId)->orderBy('id')->get();
        foreach ($mine as $room) {
            $partner = (int) $room->user_one_id === $userId ? (int) $room->user_two_id : (int) $room->user_one_id;
            $rooms[$partner] ??= $room;
        }

        return $rooms;
    }

    /**
     * Mark the messages waiting for $userId as delivered and tell each
     * sender, so their single tick becomes two grey ticks.
     *
     * Only 'sent' moves to 'delivered'; 'read' is never touched. Called when
     * the user's app fetches the chat list, which it does on open, on resume
     * and on every new message it hears of.
     *
     * @param  int  $userId  The receiving user.
     */
    public function markDelivered(int $userId): void
    {
        // Group messages are "delivered" to this user up to now (one stamp
        // instead of a row per message; see MessageResource).
        User::whereKey($userId)->update(['delivered_up_to' => now()]);

        $roomIds = Chat::where('receiver_id', $userId)->where('status', 'sent')
            ->distinct()->pluck('room_id');
        if ($roomIds->isEmpty()) {
            return;
        }

        Chat::where('receiver_id', $userId)->where('status', 'sent')
            ->update(['status' => 'delivered']);

        foreach ($roomIds as $roomId) {
            try {
                broadcast(new MessageDeliveredEvent((int) $roomId, $userId))->toOthers();
            } catch (\Throwable $e) {
                Log::error('MessageDeliveredEvent broadcast failed', [
                    'room_id' => $roomId,
                    'error' => $e->getMessage(),
                ]);
            }
        }
    }

    /**
     * Count the CONVERSATIONS (not messages) with anything unseen for a user —
     * the app-icon badge number.
     *
     * Two queries, reusing the same "unseen" predicates as the per-conversation
     * counts above: distinct 1:1 partners who sent an unseen message, plus
     * groups holding an unseen message for this user. A conversation with
     * several unseen items still counts once.
     *
     * @param  int  $authUserId  The recipient whose badge is wanted.
     * @return int Number of conversations with anything unseen.
     */
    public function unseenConversationCountForUser(int $authUserId): int
    {
        // 1:1: distinct senders with an unseen message addressed to this user
        // (same predicate as unreadCountsByPartner).
        $directKeys = Chat::where('receiver_id', $authUserId)
            ->where(function ($q) {
                $q->where('status', '!=', 'read')
                    ->orWhere(function ($q2) {
                        $q2->where('is_blurred', true)->where('is_viewed', false);
                    })
                    ->orWhere(function ($q2) {
                        $q2->where('message_type', 'reaction')->where('is_viewed', false);
                    });
            })
            ->distinct()
            ->pluck('sender_id')
            ->map(fn ($id) => 'single:'.$id);

        // Groups the user belongs to that hold an unseen message for them (same
        // predicate as unreadCountsByGroup).
        $groupKeys = Group::whereHas('members', fn ($q) => $q->where('user_id', $authUserId))
            ->whereHas('messages', function ($q) use ($authUserId) {
                $q->where('sender_id', '!=', $authUserId)
                    ->where(function ($qq) use ($authUserId) {
                        $qq->whereDoesntHave('reads', fn ($r) => $r->where('user_id', $authUserId))
                            ->orWhereHas('messageStatus', fn ($s) => $s->where('user_id', $authUserId)
                                ->where('is_blurred', true)
                                ->where('is_viewed', false));
                    });
            })
            ->pluck('id')
            ->map(fn ($id) => 'group:'.$id);

        // Like WhatsApp: muted chats never add to the app icon number, and a
        // chat marked unread counts as unread.
        $keys = $this->chatSettings->keysFor($authUserId);

        return $directKeys->merge($groupKeys)
            ->merge(array_keys($keys['unread']))
            ->unique()
            ->reject(fn ($key) => isset($keys['muted'][$key]))
            ->count();
    }

    /**
     * The chat list: every 1:1 conversation and group of $authUser, newest
     * first, one page of it.
     *
     * Each lookup (last message, room, unread count, emoji line, member
     * count) runs once for all rows, so the number of queries stays the same
     * however many conversations there are
     * (tests/Feature/Performance/ChatListQueryCountTest).
     *
     * @param  string|null  $keyword  Filter by a person's name or email, or a group's name.
     * @param  int  $perPage  Rows per page.
     * @return LengthAwarePaginator<int, \stdClass>
     */
    public function listCombined(Request $request, User $authUser, $keyword, $perPage): LengthAwarePaginator
    {
        // The app fetches this list whenever it opens, resumes or hears of a
        // new message, so this is the moment its messages reached the phone.
        $this->markDelivered($authUser->id);

        // --- Fetch one-to-one chat users ---
        $usersQuery = User::select('id', 'first_name', 'last_name', 'email', 'avatar', 'last_activity_at')
            // The newest message with each person, found in this same query.
            ->addSelect(['last_chat_id' => Chat::select('chats.id')
                ->where(function ($pair) use ($authUser) {
                    $pair->where(function ($query) use ($authUser) {
                        $query->where('chats.sender_id', $authUser->id)
                            ->whereColumn('chats.receiver_id', 'users.id');
                    })->orWhere(function ($query) use ($authUser) {
                        $query->whereColumn('chats.sender_id', 'users.id')
                            ->where('chats.receiver_id', $authUser->id);
                    });
                })
                ->latest('chats.created_at')
                ->limit(1)])
            ->where('id', '!=', $authUser->id)
            ->where(function ($query) use ($authUser) {
                $query->whereHas('senders', fn ($q) => $q->where('receiver_id', $authUser->id))
                    ->orWhereHas('receivers', fn ($q) => $q->where('sender_id', $authUser->id));
            });

        if ($keyword) {
            $usersQuery->where(function ($q) use ($keyword) {
                $q->where('first_name', 'LIKE', "%{$keyword}%")
                    ->orWhere('last_name', 'LIKE', "%{$keyword}%")
                    ->orWhere('email', 'LIKE', "%{$keyword}%");
            });
        }

        // Muted and marked-unread chats, for the row icons.
        $keys = $this->chatSettings->keysFor($authUser->id);

        $partners = $usersQuery->get();
        $lastChats = Chat::whereIn('id', $partners->pluck('last_chat_id')->filter())->get()->keyBy('id');
        $unreadByPartner = $this->unreadCountsByPartner($authUser->id);

        // The room the messages are in, whoever sat first: looking only
        // for (lower id, higher id) opened a second, empty room whenever
        // the other person had started the chat.
        $rooms = $this->roomsByPartner($authUser->id);
        foreach ($partners as $user) {
            $rooms[$user->id] ??= Room::create([
                'user_one_id' => min($authUser->id, $user->id),
                'user_two_id' => max($authUser->id, $user->id),
            ]);
        }
        $emojiByRoom = $this->emojis->previews('single', $partners->mapWithKeys(fn ($user) => [
            $rooms[$user->id]->id => $lastChats->get($user->getAttribute('last_chat_id'))?->created_at,
        ])->all(), $authUser->id);

        // @var widens the precise per-key object shape so the later merge() with
        // the group collection type-checks (PHPStan infers conflicting literal
        // shapes — `type: 'single'` vs `'group'` — otherwise).
        /** @var \Illuminate\Support\Collection<int, \stdClass> $users */
        $users = collect($partners->map(function ($user) use ($authUser, $keys, $lastChats, $rooms, $emojiByRoom, $unreadByPartner) {
            $lastChat = $lastChats->get($user->getAttribute('last_chat_id'));
            $room = $rooms[$user->id];

            return (object) [
                'type' => 'single',
                'room_id' => $room->id,
                'id' => $user->id,
                'name' => trim("{$user->first_name} {$user->last_name}"),
                'avatar' => $user->avatar ? asset($user->avatar) : asset('default/default_image.jpg'),
                // 'last_message' => $lastChat?->text,
                'last_message' => $lastChat?->text,
                'last_message_file' => $lastChat?->file,
                'last_message_type' => $lastChat?->message_type,
                // View state drives the label ("Sealed photo" vs "Photo",
                // "Reaction back" vs "Reaction", "Photo sent" vs "Opened your
                // photo"). Received = the other party sent it; viewed = the
                // receiver has opened/watched it.
                'last_message_received' => $lastChat !== null
                    && $lastChat->sender_id !== $authUser->id,
                'last_message_viewed' => $lastChat !== null && (bool) $lastChat->is_viewed,
                'last_message_time' => $lastChat?->created_at,
                'last_emoji' => $emojiByRoom[$room->id] ?? null,
                'is_active' => $user->last_activity_at && $user->last_activity_at->gt(now()->subMinutes(5)),
                'member_count' => null,
                'unread_count' => $unreadByPartner[$user->id] ?? 0,
                'muted' => isset($keys['muted']['single:'.$user->id]),
                'marked_unread' => isset($keys['unread']['single:'.$user->id]),
            ];
        }));

        // --- Fetch groups ---
        $groupsQuery = Group::whereHas('members', fn ($q) => $q->where('user_id', $authUser->id))
            ->withCount('members')
            // The newest message of each group, found in this same query.
            ->addSelect(['last_message_id' => GroupMessage::select('group_messages.id')
                ->whereColumn('group_messages.group_id', 'groups.id')
                ->latest('group_messages.created_at')
                ->limit(1)]);

        if ($keyword) {
            $groupsQuery->where('name', 'LIKE', "%{$keyword}%");
        }

        $memberGroups = $groupsQuery->get();
        $lastMessages = GroupMessage::whereIn('id', $memberGroups->pluck('last_message_id')->filter())->get()->keyBy('id');
        $senderNames = User::whereIn('id', $lastMessages->pluck('sender_id')->unique())->pluck('first_name', 'id');
        $statuses = GroupMessageUserStatus::whereIn('message_id', $lastMessages->keys())
            ->where('user_id', $authUser->id)
            ->get()
            ->keyBy('message_id');
        $unreadByGroup = $this->unreadCountsByGroup($authUser->id, $memberGroups->modelKeys());
        $emojiByGroup = $this->emojis->previews('group', $memberGroups->mapWithKeys(fn ($group) => [
            $group->id => $lastMessages->get($group->getAttribute('last_message_id'))?->created_at,
        ])->all(), $authUser->id);

        //
        /** @var \Illuminate\Support\Collection<int, \stdClass> $groups */
        $groups = collect($memberGroups->map(function ($group) use ($authUser, $keys, $lastMessages, $senderNames, $statuses, $unreadByGroup, $emojiByGroup) {
            $lastMessage = $lastMessages->get($group->getAttribute('last_message_id'));

            // Group view state is per-member (group_message_user_statuses), not
            // a column on the message. Received = someone else sent it; viewed =
            // this member has a status row flagged viewed (absent → not viewed).
            $gReceived = false;
            $gViewed = false;
            $gSender = null;
            if ($lastMessage !== null) {
                $gReceived = $lastMessage->getAttribute('sender_id') !== $authUser->id;
                // Who sent it, so the list reads "Maya: 📷 Photo" as WhatsApp
                // does in a group; nothing for the viewer's own message.
                $gSender = $gReceived
                    ? ($senderNames[$lastMessage->getAttribute('sender_id')] ?? null)
                    : null;
                $status = $statuses->get($lastMessage->getAttribute('id'));
                $gViewed = $status !== null && (bool) $status->is_viewed;
            }

            return (object) [
                'type' => 'group',
                'room_id' => $group->id,
                'id' => $group->id,
                'name' => $group->name,
                'avatar' => $group->avatar ? asset($group->avatar) : asset('default/default_image.jpg'),
                // 'last_message' => $lastMessage?->text,
                'last_message' => $lastMessage?->text,
                'last_message_file' => $lastMessage?->file,
                // getAttribute (not ->message_type): the group last-message is
                // statically a base Eloquent Model here, so the magic property
                // trips Larastan; getAttribute is a real method returning mixed.
                'last_message_type' => $lastMessage?->getAttribute('message_type'),
                'last_message_received' => $gReceived,
                'last_message_viewed' => $gViewed,
                'last_message_sender' => $gSender,
                'last_message_time' => $lastMessage?->created_at,
                'last_emoji' => $emojiByGroup[$group->id] ?? null,
                'is_active' => false,
                'member_count' => (int) $group->getAttribute('members_count'),
                'unread_count' => $unreadByGroup[$group->id] ?? 0,
                'muted' => isset($keys['muted']['group:'.$group->id]),
                'marked_unread' => isset($keys['unread']['group:'.$group->id]),
            ];
        }));

        // --- Merge + sort ---
        $combined = $users->merge($groups)
            ->sortByDesc(fn ($chat) => $chat->last_message_time)
            ->values();

        // --- Manual pagination ---
        $currentPage = LengthAwarePaginator::resolveCurrentPage();
        $pagedData = $combined->slice(($currentPage - 1) * $perPage, $perPage)->values();

        $paginator = new LengthAwarePaginator(
            $pagedData,
            $combined->count(),
            $perPage,
            $currentPage,
            ['path' => $request->url(), 'query' => $request->query()]
        );

        return $paginator;
    }
}
