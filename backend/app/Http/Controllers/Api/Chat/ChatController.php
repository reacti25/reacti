<?php

namespace App\Http\Controllers\Api\Chat;

use App\Http\Controllers\Controller;
use App\Http\Requests\Chat\DeleteChatMessageRequest;
use App\Http\Requests\Chat\EditChatMessageRequest;
use App\Http\Requests\Chat\SendChatMessageRequest;
use App\Http\Resources\ChatMessageResource;
use App\Http\Resources\ChatResource;
use App\Http\Resources\CombinedChatResource;
use App\Http\Resources\PaginatedCollection;
use App\Models\User;
use App\Services\ChatService;
use App\Services\FriendService;
use App\Services\OneTimeMediaService;
use App\Traits\ApiResponse;
use Illuminate\Database\Eloquent\Collection as EloquentCollection;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\BinaryFileResponse;

/**
 * Handles 1:1 (direct) chat messaging for the API.
 *
 * Backs the authenticated `auth/chat` routes: sending messages, viewing
 * conversations, the combined chat list, seen/read receipts, deleting
 * messages or whole conversations. This controller is
 * central to the patent flow — media in a `normal` message is stored
 * `is_blurred`, and `markAsViewed()` is the `mark-viewed` endpoint that
 * unblurs it and triggers the receiver's silent reaction recording.
 *
 * This is a thin controller — it validates input, applies soft-failure
 * guard clauses, and shapes responses; all business logic lives in
 * {@see ChatService}.
 */
class ChatController extends Controller
{
    use ApiResponse;

    /**
     * @param  ChatService  $chatService  Direct-chat messaging business logic.
     * @param  FriendService  $friends  The friends-only rule for sending.
     */
    public function __construct(
        private readonly ChatService $chatService,
        private readonly FriendService $friends,
    ) {
        parent::__construct();
    }

    /**
     * Send a message in a 1:1 chat.
     *
     * Validates the request and rejects an invalid/self receiver, then
     * delegates to {@see ChatService::send()} which finds or creates the
     * `Room`, stores the `chats` row (media `normal` messages get
     * `is_blurred=true`), broadcasts `MessageSendEvent` (and
     * `MessageReactionEvent` for reaction messages), and fans out Firebase
     * push notifications.
     *
     * @param  SendChatMessageRequest  $request  Body: text, file, message_type, reply_to_id
     * @param  int  $receiver_id  URL param: the user being messaged
     */
    public function send(SendChatMessageRequest $request, $receiver_id): JsonResponse
    {
        $sender_id = Auth::guard('api')->id();
        $receiver_exist = User::where('id', $receiver_id)->first();

        if (! $receiver_exist || $receiver_id == $sender_id) {
            return response()->json([
                'success' => false,
                'message' => 'User not found or cannot chat with yourself',
                'data' => [],
                'code' => 200,
            ]);
        }

        // Friends only, no block either way: opening a sealed photo films the
        // viewer and sends the clip back, so a stranger must never reach them.
        if (! $this->friends->canMessage($sender_id, (int) $receiver_id)) {
            return response()->json([
                'success' => false,
                'message' => 'You can only message friends.',
                'data' => [],
                'code' => 403,
            ], 403);
        }

        $chat = $this->chatService->send($request, $receiver_id, $sender_id);

        return response()->json([
            'success' => true,
            'message' => 'Message Sent Successfully.',
            'data' => ['chat' => new ChatResource($chat)],
            'code' => 200,
        ]);
    }

    /**
     * Edit the text of the auth user's own 1:1 message.
     *
     * Delegates to {@see ChatService::editMessage()}, which enforces that the
     * caller is the sender and that the message is still within its 10-minute
     * edit window. Returns the updated message, a 404 when it is missing or
     * not editable, or a 422 when the edit window has passed.
     *
     * @param  EditChatMessageRequest  $request  Body: text
     * @param  int  $message_id  URL param: the message to edit
     */
    public function editMessage(EditChatMessageRequest $request, $message_id): JsonResponse
    {
        $authUser = Auth::guard('api')->user();

        $result = $this->chatService->editMessage((int) $message_id, $request->text, $authUser);

        if ($result === 'expired') {
            return response()->json([
                'success' => false,
                'message' => 'You can only edit a message within 10 minutes of sending it.',
                'data' => null,
                'code' => 422,
            ], 422);
        }

        if ($result === 'not_found') {
            return response()->json([
                'success' => false,
                'message' => 'Message not found or you cannot edit this message',
                'data' => null,
                'code' => 404,
            ], 404);
        }

        return response()->json([
            'success' => true,
            'message' => 'Message updated successfully',
            'data' => ['chat' => new ChatResource($result)],
            'code' => 200,
        ]);
    }

    /**
     * Mark a media message as viewed (unblur it for the receiver).
     *
     * This is the second leg of the patent flow — the client calls
     * this when the user taps the blurred preview. Delegates to
     * {@see ChatService::markAsViewed()} which flips `is_blurred=false`
     * and `is_viewed=true` on the chat row, then broadcasts
     * `MessageReadEvent($room_id, $viewer_id)` so the sender's client can
     * swap a "sent" indicator for "viewed" without polling.
     *
     * Scoped by `receiver_id = current user`, so a third party who
     * guesses a message id can't forge a viewed indicator → 404.
     *
     * @param  int  $message_id  The chat row id to mark viewed.
     */
    public function markAsViewed($message_id): JsonResponse
    {
        $user_id = Auth::guard('api')->id();

        $chat = $this->chatService->markAsViewed($message_id, $user_id);

        if (! $chat) {
            return response()->json([
                'success' => false,
                'message' => 'Message not found',
                'code' => 404,
            ]);
        }

        return response()->json([
            'success' => true,
            'message' => 'Message marked as viewed',
            'data' => ['chat' => $chat],
            'code' => 200,
        ]);
    }

    /**
     * Stream a one-time photo or video to the app.
     *
     * Public route guarded by the signature in the link, not a login (see
     * {@see OneTimeMediaService}). `no-store` keeps the CDN and any proxy from
     * holding a copy; the binary response honours range requests, which video
     * playback needs.
     *
     * @param  int  $message_id  The chat row the link names.
     * @param  string  $signature  The HMAC from the link.
     * @return BinaryFileResponse|JsonResponse The file, or a 404 envelope when
     *                                         the link is wrong, closed or erased.
     */
    public function oneTimeMedia(OneTimeMediaService $oneTimeMedia, $message_id, string $signature)
    {
        $path = $oneTimeMedia->resolvePath((int) $message_id, $signature);

        if ($path === null) {
            return response()->json([
                'success' => false,
                'message' => 'Media not available',
                'data' => null,
                'code' => 404,
            ], 404);
        }

        // response()->file() marks the response public by default; a one-time
        // file must never be kept by the CDN or a proxy.
        $response = response()->file($path);
        $response->setPrivate();
        $response->headers->addCacheControlDirective('no-store');

        return $response;
    }

    /**
     * The original sender finished watching a one-time reaction: erase the
     * whole exchange (media + reaction) from the server and both phones.
     *
     * Delegates to {@see OneTimeMediaService::finish()}, which only accepts
     * the reaction's recipient. A repeat call finds nothing and gets the 404.
     *
     * @param  int  $message_id  The one-time reaction that was watched.
     */
    public function finishOneTime(OneTimeMediaService $oneTimeMedia, $message_id): JsonResponse
    {
        $erased = $oneTimeMedia->finish((int) $message_id, Auth::guard('api')->id());

        return response()->json([
            'success' => $erased,
            'message' => $erased ? 'One-time exchange erased' : 'Message not found',
            'data' => null,
            'code' => $erased ? 200 : 404,
        ], $erased ? 200 : 404);
    }

    /**
     * The viewer took a screenshot of a one-time message: tell its sender.
     *
     * Delegates to {@see OneTimeMediaService::recordScreenshot()}, which only
     * accepts the message's recipient. Anything else gets the 404.
     *
     * @param  int  $message_id  The one-time media or reaction that was on screen.
     */
    public function oneTimeScreenshot(OneTimeMediaService $oneTimeMedia, $message_id): JsonResponse
    {
        $recorded = $oneTimeMedia->recordScreenshot((int) $message_id, Auth::guard('api')->id());

        return response()->json([
            'success' => $recorded,
            'message' => $recorded ? 'Screenshot recorded' : 'Message not found',
            'data' => null,
            'code' => $recorded ? 200 : 404,
        ], $recorded ? 200 : 404);
    }

    /**
     * Get the full conversation between the auth user and another user.
     *
     * Delegates to {@see ChatService::conversation()} which marks the
     * other user's messages as read, finds or creates the `Room`, and
     * returns all messages (paginated with a very large page size). Each
     * message is tagged with `is_my_text` and a `should_show_blur` flag —
     * true only for media the auth user has received but not yet viewed,
     * which is what drives the patent blur placeholder. Also reports
     * mutual block status.
     *
     * @param  int  $receiver_id  URL param: the other participant
     * @return JsonResponse receiver, sender, room, chat messages,
     *                      pagination, and block flags
     */
    public function conversation($receiver_id, Request $request): JsonResponse
    {
        $sender_id = Auth::guard('api')->id();

        // Cursor pagination is opt-in via `limit` (+ optional `before` message
        // id); absent → full-thread mode, unchanged for the live App Store app.
        $limit = $request->filled('limit') ? (int) $request->input('limit') : null;
        $before = $request->input('before');
        $before = ($before !== null && $before !== '') ? (int) $before : null;

        $result = $this->chatService->conversation($receiver_id, $sender_id, $limit, $before);

        // `has_more` is present in BOTH modes (additive — contract-safe); cursor
        // adds before/limit, full keeps total/current_page/last_page/per_page.
        $pagination = ['has_more' => $result['has_more']];
        if ($result['mode'] === 'cursor') {
            $messages = $result['chat']; // newest-first Collection
            $pagination['before'] = $result['before'];
            $pagination['limit'] = $result['limit'];
        } else {
            $chat = $result['chat']; // LengthAwarePaginator
            $messages = $chat->items();
            $pagination['total'] = $chat->total();
            $pagination['current_page'] = $chat->currentPage();
            $pagination['last_page'] = $chat->lastPage();
            $pagination['per_page'] = $chat->perPage();
        }

        // One query for the whole page's emoji, not one per message.
        (new EloquentCollection(is_array($messages) ? $messages : $messages->all()))->load('emojis.user:id,first_name,last_name');

        $data = [
            'receiver' => $result['receiver'],
            'sender' => $result['sender'],
            'room' => $result['room'],
            'chat' => ChatMessageResource::collection($messages),
            'pagination' => $pagination,
            'is_blocked' => $result['is_blocked'],
            'block_by_me' => $result['block_by_me'],
            'can_message' => $result['can_message'],
        ];

        return response()->json([
            'success' => true,
            'message' => 'Messages retrieved successfully',
            'data' => $data,
            'code' => 200,
        ]);
    }

    /**
     * Mark every message from a given sender to the auth user as read.
     *
     * Rejects an invalid/self user, then delegates the update to
     * {@see ChatService::seenAll()}.
     *
     * @param  int  $receiver_id  URL param: the other user whose messages
     *                            (sent to the auth user) get marked read
     * @return JsonResponse Success, or a soft failure if the user is
     *                      invalid or is the auth user themselves
     */
    public function seenAll($receiver_id): JsonResponse
    {
        $sender_id = Auth::guard('api')->id();

        $receiver_exist = User::where('id', $receiver_id)->first();

        if (! $receiver_exist || $receiver_id == $sender_id) {
            return response()->json(['success' => false, 'message' => 'User not found or cannot chat with this user.', 'data' => [], 'code' => 200]);
        }

        $chat = $this->chatService->seenAll($receiver_id, $sender_id);

        $data = [
            'chat' => $chat,
        ];

        return response()->json([
            'success' => true,
            'message' => 'Message Seen Successfully.',
            'data' => $data,
            'code' => 200,
        ]);
    }

    /**
     * Delete the entire conversation with another user.
     *
     * Delegates to {@see ChatService::deleteChat()}, which soft-deletes
     * every message in the shared room and then deletes the room itself.
     *
     * @param  int  $receiver_id  URL param: the other participant
     * @return JsonResponse Success, or 404 if no conversation exists
     */
    public function deleteChat($receiver_id): JsonResponse
    {
        $sender_id = Auth::guard('api')->id();

        $deleted = $this->chatService->deleteChat($receiver_id, $sender_id);

        if (! $deleted) {
            return response()->json([
                'success' => false,
                'message' => 'Conversation not found',
                'data' => [],
                'code' => 404,
            ]);
        }

        return response()->json([
            'success' => true,
            'message' => 'Conversation deleted successfully',
            'data' => [],
            'code' => 200,
        ]);
    }

    /**
     * Delete a single chat message (soft-delete on the `chats` row).
     *
     * Validates the request, then delegates to
     * {@see ChatService::deleteMessage()}. Only the sender may delete a
     * message for everyone; anyone else, the receiver included, gets 404. The
     * service broadcasts `MessageDeletedEvent($chatId, $roomId,
     * 'for_everyone')` on a successful delete so listening clients can
     * remove the row from their conversation view without polling.
     *
     * @param  DeleteChatMessageRequest  $request  Body: message_id (the chat row to delete)
     */
    public function deleteMessage(DeleteChatMessageRequest $request): JsonResponse
    {
        $authUser = Auth::guard('api')->user();

        [$deleted, $chat] = $this->chatService->deleteMessage($request->message_id, $authUser);

        if ($deleted) {
            return response()->json([
                'success' => true,
                'message' => 'Message deleted successfully',
                'data' => ['deleted_count' => $deleted],
                'code' => 200,
            ]);
        }

        return response()->json([
            'success' => false,
            'message' => 'Message not found or you do not have permission to delete it',
            'data' => null,
            'code' => 404,
        ], 404);
    }

    /**
     * Hide a message for the auth user only ("delete for me").
     *
     * Unlike {@see deleteMessage()} (which removes it for everyone), this records
     * a per-user deletion so the message is excluded from this user's fetches on
     * every device, while it stays intact for the other party. Available on any
     * message the user is a participant in (their own or the peer's).
     *
     * @param  DeleteChatMessageRequest  $request  Body: message_id
     */
    public function deleteForMe(DeleteChatMessageRequest $request): JsonResponse
    {
        $authUser = Auth::guard('api')->user();

        $hidden = $this->chatService->deleteForMe((int) $request->message_id, $authUser);

        if (! $hidden) {
            return response()->json([
                'success' => false,
                'message' => 'Message not found',
                'data' => null,
                'code' => 404,
            ], 404);
        }

        return response()->json([
            'success' => true,
            'message' => 'Message deleted for you',
            'data' => null,
            'code' => 200,
        ]);
    }

    /**
     * Build the unified chat list of 1:1 conversations and groups.
     *
     * Delegates to {@see ChatService::listCombined()}, which collects users
     * the auth user has exchanged messages with plus all groups they belong
     * to, attaches each entry's last message and metadata, merges and sorts
     * the two sets by last-message time, and paginates the result manually.
     *
     * @param  Request  $request  Query: keyword (optional), per_page
     * @return JsonResponse PaginatedCollection of CombinedChatResource
     */
    public function listCombined(Request $request): JsonResponse
    {
        $authUser = Auth::guard('api')->user();
        $keyword = $request->get('keyword');
        // Every chat by default: the app asks once and never requests page 2,
        // so a limit of 10 hid older chats. Matches the 1:1 thread's page size.
        $perPage = $request->get('per_page', 100000);

        // The app opens its chat list all the time: the clock for erasing
        // one-time media nobody comes back to (no scheduler on the servers).
        OneTimeMediaService::sweepEverywhereHourly();

        $paginator = $this->chatService->listCombined($request, $authUser, $keyword, $perPage);

        return $this->success(
            new PaginatedCollection($paginator, 'chats', CombinedChatResource::class),
            'Combined chat list retrieved successfully.'
        );
    }
}
