<?php

namespace App\Services;

use App\Events\GroupMessageReadEvent;
use App\Events\GroupMessageSendEvent;
use App\Events\GroupMessageViewedEvent;
use App\Events\GroupOneTimeChangedEvent;
use App\Helpers\Helper;
use App\Http\Controllers\Api\Chat\Group\GroupMessageController;
use App\Http\Resources\MessageResource;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageDeletion;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\User;
use Illuminate\Contracts\Pagination\LengthAwarePaginator;
use Illuminate\Database\Eloquent\Collection as EloquentCollection;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

use function Illuminate\Support\defer;

/**
 * Business logic for group chat messaging.
 *
 * Extracted from {@see GroupMessageController}
 * so the controller only validates input, applies soft-failure guard
 * clauses (group missing, not a member, not an admin), and shapes the
 * JSON response. This service is central to the patent flow for groups:
 * {@see GroupMessageService::sendMessage()} stores group media with
 * per-recipient `is_blurred=true` rows in `group_message_user_status`,
 * and {@see GroupMessageService::markAsViewed()} performs the per-user
 * `mark-viewed` unblur. All DB writes, the `GroupMessageSendEvent`
 * broadcast, and the Firebase notification fan-out are reproduced
 * verbatim from the pre-refactor controller — no behaviour change.
 */
class GroupMessageService
{
    /** Minutes after sending during which the sender may still edit a message. */
    private const EDIT_WINDOW_MINUTES = 10;

    /**
     * @param  Notifier  $notifier  Every push, through the member's notification choices.
     * @param  ChatSettingsService  $chatSettings  Mute and "mark as unread" per chat.
     */
    public function __construct(
        private readonly ChatService $chatService,
        private readonly GroupOneTimeMediaService $oneTimeMedia,
        private readonly OneTimeMediaService $oneTimeFiles,
        private readonly Notifier $notifier,
        private readonly ChatSettingsService $chatSettings,
    ) {}

    /**
     * Send a message to a group.
     *
     * A `normal` message carrying media is blurred for recipients but not
     * for the sender — so a `group_message_user_status` row is bulk
     * inserted for every member up front (`is_blurred=false` for the
     * sender, `true` for others), making each member's blur/unblur
     * independent. The message is broadcast via `GroupMessageSendEvent`
     * and a Firebase push is fanned out to every member except the sender
     * (best-effort).
     *
     * The caller is responsible for confirming the group exists and that
     * the auth user is a member before invoking this method.
     *
     * @param  Request  $request  The incoming request (text, file, message_type, reply_to_message_id).
     * @param  int  $group_id  The target group.
     * @param  Group  $group  The resolved target group.
     * @param  User  $authUser  The authenticated sender.
     * @return GroupMessage The created message with relations eager-loaded.
     */
    public function sendMessage(Request $request, $group_id, Group $group, User $authUser): GroupMessage
    {
        $messageType = $request->input('message_type', 'normal');
        $oneTime = $request->hasFile('file') && $this->isOneTimeSend($request, $messageType);

        // FILE UPLOAD. A one-time file goes to the private disk, never behind
        // the CDN (see OneTimeMediaService).
        $file = null;
        if ($oneTime) {
            $file = $this->oneTimeFiles->store($request->file('file'));
        } elseif ($request->hasFile('file')) {
            $file = Helper::fileUpload(
                $request->file('file'),
                'group_message',
                time().'group_chat_image'.$request->file('file')
            );
        }

        // Only normal + media messages are blurred for recipients
        $isBlurredForRecipients = ($messageType === 'normal' && $file !== null);

        // SAVE MESSAGE
        $message = GroupMessage::create([
            'group_id' => $group_id,
            'sender_id' => $authUser->id,
            'text' => $request->text,
            'file' => $file,
            'status' => 'sent',
            'message_type' => $messageType,
            'reply_to_message_id' => $request->reply_to_message_id,
            'one_time' => $oneTime,
            // Only a reaction has a place in its media's timeline.
            'media_offset_ms' => $messageType === 'reaction' ? $request->input('media_offset_ms') : null,
        ]);

        // -------------------------------------------------------
        // FIX #1 + FIX #2:
        // Message send হওয়ার সাথে সাথেই সব member-এর status create করো।
        // Sender: is_blurred = false (সে নিজের message দেখতে পাবে)
        // Others: is_blurred = true যদি normal+media হয়, নাহলে false
        // -------------------------------------------------------
        $memberIds = $group->members()->pluck('user_id');
        $now = now();

        $statusRows = $memberIds->map(function ($memberId) use ($message, $authUser, $isBlurredForRecipients, $now) {
            $isSender = ($memberId == $authUser->id);

            return [
                'message_id' => $message->id,
                'user_id' => $memberId,
                'is_viewed' => false,
                'is_blurred' => $isSender ? false : $isBlurredForRecipients,
                'created_at' => $now,
                'updated_at' => $now,
            ];
        })->toArray();

        GroupMessageUserStatus::insert($statusRows); // Bulk insert — একটাই query

        // PRE-LOAD RELATIONS
        $message->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'group:id,name,avatar',
            'replyTo.sender:id,first_name,last_name,avatar',
            'replyTo.messageStatus' => fn ($q) => $q->where('user_id', $authUser->id),
            'messageStatus' => fn ($q) => $q->where('user_id', $authUser->id),
        ]);

        // Answer the sender first, tell everyone else right after: the
        // realtime sends and the pushes took most of a 2.2 s group send in
        // production, and the sender's message showed as "sending" all that
        // time. This runs once the answer has gone out (Laravel's defer).
        defer(function () use ($message, $group_id, $group, $authUser, $messageType, $file, $request) {
            // BROADCAST TO GROUP MEMBERS
            // The message is already persisted above, so a realtime fan-out failure
            // (Pusher down/misconfigured, transport error) must NOT fail the send:
            // an uncaught throw here 500s the request, and the sender's client then
            // drops its optimistic bubble — the message vanishes for the sender even
            // though it was saved and others may have received it. Log and move on.
            try {
                GroupMessageSendEvent::sendToMembers($message);
            } catch (Throwable $e) {
                Log::error('GroupMessageSendEvent broadcast failed', [
                    'message_id' => $message->id,
                    'group_id' => $group_id,
                    'error' => $e->getMessage(),
                ]);
            }

            // FIREBASE NOTIFICATION (all members except sender), best-effort.
            $messagePreview = '';
            $repliedTo = $message->reply_to_message_id
                ? GroupMessage::whereKey($message->reply_to_message_id)->value('sender_id')
                : null;

            if ($messageType === 'reaction') {
                // WhatsApp's rule: only the author of the message hears about a
                // reaction to it. Members whose photo is still sealed hear nothing.
                $messagePreview = $authUser->first_name."'s reaction is back";
            } elseif ($file) {
                $ext = strtolower(pathinfo($file, PATHINFO_EXTENSION));
                $imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'webp'];
                $videoExtensions = ['mp4', 'mov', 'avi', 'mkv'];

                if (in_array($ext, $imageExtensions)) {
                    $messagePreview = '📷 Photo';
                } elseif (in_array($ext, $videoExtensions)) {
                    $messagePreview = '🎥 Video';
                } else {
                    $messagePreview = '📎 File';
                }
            } else {
                $messagePreview = Str::limit($request->text ?? '', 50);
            }

            $this->pushToGroupMembers(
                $group,
                $authUser,
                $messagePreview,
                $message->id,
                $repliedTo !== null ? (int) $repliedTo : null,
                onlyRepliedTo: $messageType === 'reaction',
            );
        }, always: true);

        return $message;
    }

    /**
     * Whether this send is one-time: the sender asked for it, or it is a
     * reaction to one-time media (a reaction always follows its media, so an
     * old app's reaction to a one-timer is protected too).
     *
     * @param  string  $messageType  `normal` or `reaction`.
     */
    private function isOneTimeSend(Request $request, string $messageType): bool
    {
        if ($messageType === 'reaction') {
            return (bool) GroupMessage::whereKey($request->reply_to_message_id)->value('one_time');
        }

        return $request->boolean('one_time');
    }

    /**
     * Fan out a Firebase push to the group's members except the sender,
     * through {@see Notifier} (their switches, preview and mutes).
     *
     * Shared by {@see sendMessage()} and {@see forwardToGroup()}. A reply to
     * a member's own message reaches them even in a muted group, as in
     * WhatsApp; a reaction reaches only the author of its photo.
     *
     * @param  Group  $group  The group whose members to notify.
     * @param  User  $authUser  The sender to exclude and attribute the push to.
     * @param  string  $preview  The already-formatted notification body.
     * @param  int  $messageId  Opened when the notification is tapped.
     * @param  int|null  $repliedToId  The author of the message this replies to.
     * @param  bool  $onlyRepliedTo  Notify only that author (reactions).
     */
    private function pushToGroupMembers(
        Group $group,
        User $authUser,
        string $preview,
        int $messageId,
        ?int $repliedToId = null,
        bool $onlyRepliedTo = false,
    ): void {
        $senderName = trim($authUser->first_name.' '.$authUser->last_name);

        $groupMembers = $group->members()
            ->where('user_id', '!=', $authUser->id)
            ->when($onlyRepliedTo, fn ($q) => $q->where('user_id', $repliedToId ?? 0))
            ->with('user.firebaseTokens')
            ->get();

        foreach ($groupMembers as $member) {
            if (! $member->user || $member->user->firebaseTokens->isEmpty()) {
                continue;
            }

            $notifyData = [
                'title' => $group->name.' • '.$senderName,
                'body' => $preview,
                'icon' => $authUser->avatar ?? config('settings.logo'),
                // Deep-link routing (all strings, per FCM). On tap the member
                // opens this group at this message.
                'data' => [
                    'type' => 'chat_group',
                    'roomId' => (string) $group->id,
                    'name' => (string) $group->name,
                    'groupImage' => (string) ($group->avatar ?? ''),
                    'messageId' => (string) $messageId,
                ],
            ];

            $badge = $this->chatService->unseenConversationCountForUser($member->user->id);
            $this->notifier->notify(
                $member->user,
                $onlyRepliedTo ? 'reactions' : 'groups',
                $notifyData,
                'group',
                $group->id,
                repliesToThem: $repliedToId === (int) $member->user->id,
                badge: $badge,
            );
        }
    }

    /**
     * Forward a message's text/media into [$group].
     *
     * Mirrors {@see sendMessage()} but reuses the original message's stored file
     * path (no re-upload) and stamps `forwarded_from` with the original author.
     * Forwarded media stays sealed per-recipient (patent flow); the message is
     * always stored as `normal`. Broadcasts and pushes like a normal send. The
     * caller must confirm the forwarder is a group member first.
     *
     * @param  Group  $group  The destination group.
     * @param  User  $authUser  The user doing the forwarding.
     * @param  string|null  $text  The original message text.
     * @param  string|null  $file  The original stored file path (or null).
     * @param  int|null  $forwardedFrom  The original author's id.
     * @return GroupMessage The created forwarded message.
     */
    public function forwardToGroup(Group $group, User $authUser, ?string $text, ?string $file, ?int $forwardedFrom): GroupMessage
    {
        // Forwarded normal media stays sealed for recipients (patent flow).
        $isBlurredForRecipients = $file !== null;

        $message = GroupMessage::create([
            'group_id' => $group->id,
            'sender_id' => $authUser->id,
            'forwarded_from' => $forwardedFrom,
            'text' => $text,
            'file' => $file,
            'status' => 'sent',
            'message_type' => 'normal',
        ]);

        // Per-member blur/view status rows (the forwarder sees it unblurred).
        $memberIds = $group->members()->pluck('user_id');
        $now = now();
        $statusRows = $memberIds->map(function ($memberId) use ($message, $authUser, $isBlurredForRecipients, $now) {
            $isSender = ($memberId == $authUser->id);

            return [
                'message_id' => $message->id,
                'user_id' => $memberId,
                'is_viewed' => false,
                'is_blurred' => $isSender ? false : $isBlurredForRecipients,
                'created_at' => $now,
                'updated_at' => $now,
            ];
        })->toArray();
        GroupMessageUserStatus::insert($statusRows);

        $message->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'group:id,name,avatar',
            'messageStatus' => fn ($q) => $q->where('user_id', $authUser->id),
        ]);

        try {
            GroupMessageSendEvent::sendToMembers($message);
        } catch (Throwable $e) {
            Log::error('GroupMessageSendEvent (forward) broadcast failed', [
                'message_id' => $message->id,
                'group_id' => $group->id,
                'error' => $e->getMessage(),
            ]);
        }

        // Best-effort push to members except the forwarder.
        $preview = $file ? '📎 Forwarded media' : Str::limit($text ?? '', 50);
        $this->pushToGroupMembers($group, $authUser, $preview, $message->id);

        return $message;
    }

    /**
     * Edit the text of a group message.
     *
     * Only the original sender may edit, and only their own message in
     * that group — any other caller gets a `null` result so the
     * controller can respond with a 404 envelope. The caller is
     * responsible for confirming the group exists and that the auth user
     * is a member before invoking this method.
     *
     * Only the sender may edit, only within {@see self::EDIT_WINDOW_MINUTES}
     * minutes of sending, and reaction clips (no editable body) are refused.
     * On success the text is replaced and `edited_at` is stamped.
     *
     * @param  Request  $request  The incoming request (text).
     * @param  int  $group_id  The group.
     * @param  int  $message_id  The message to edit.
     * @param  User  $authUser  The authenticated user.
     * @return GroupMessage|string The updated message, or a failure reason:
     *                             `'not_found'` (missing / not sender / reaction)
     *                             or `'expired'` (past the edit window).
     */
    public function editMessage(Request $request, $group_id, $message_id, User $authUser): GroupMessage|string
    {
        $message = GroupMessage::where('id', $message_id)
            ->where('group_id', $group_id)
            ->where('sender_id', $authUser->id)
            ->first();

        // Missing, not the sender's, or a reaction clip (no editable text).
        if (! $message || $message->message_type === 'reaction') {
            return 'not_found';
        }

        if ($message->created_at->lt(now()->subMinutes(self::EDIT_WINDOW_MINUTES))) {
            return 'expired';
        }

        $message->text = $request->text;
        $message->edited_at = now();
        $message->save();

        $message->load([
            'sender:id,first_name,last_name,avatar,last_activity_at',
            'group:id,name,avatar',
        ]);

        return $message;
    }

    /**
     * Hide a group message for the auth user only ("delete for me").
     *
     * Records a per-user deletion so the message is excluded from this user's
     * group fetches on every device, while it stays for everyone else. The
     * caller must be a member of the message's group. This is the group
     * counterpart of {@see ChatService::deleteForMe()}; group "delete for
     * everyone" is a separate, admin-only path.
     *
     * @param  int  $message_id  The group message to hide.
     * @param  User  $authUser  The authenticated user.
     * @return bool True when the message existed and was hidden.
     */
    public function deleteForMe(int $message_id, User $authUser): bool
    {
        $message = GroupMessage::find($message_id);
        if (! $message) {
            return false;
        }

        $group = Group::find($message->group_id);
        if (! $group || ! $group->isMember($authUser->id)) {
            return false;
        }

        GroupMessageDeletion::firstOrCreate([
            'message_id' => $message->id,
            'user_id' => $authUser->id,
        ]);

        return true;
    }

    /**
     * Get a group's messages, paginated, for a member.
     *
     * Each message is eager-loaded with the caller's own
     * `group_message_user_status` (their blur/viewed state). Legacy
     * messages predating per-user status tracking are backfilled with an
     * `insertOrIgnore` and reloaded, so the blur logic works for old data
     * too. The caller is responsible for confirming the group exists and
     * that the auth user is a member before invoking this method.
     *
     * Supports two modes: cursor lazy-load when the request carries `limit`
     * (newest page, then older via `before=<id>`), and the backward-compatible
     * full thread otherwise.
     *
     * @param  Request  $request  Query: `limit` (+ optional `before`) for cursor mode; else `per_page`.
     * @param  int  $group_id  The group.
     * @param  User  $authUser  The authenticated member.
     * @return array<string, mixed> Keys: `mode` (`cursor`|`full`), `messages`
     *                              (Collection of GroupMessage), `has_more`
     *                              (bool); full mode also has `paginator`,
     *                              cursor mode also has `before` and `limit`.
     */
    public function getMessages(Request $request, $group_id, User $authUser): array
    {
        $authUserId = $authUser->id;
        // Erase this group's one-time exchanges that are over before showing it.
        $this->oneTimeMedia->sweep((int) $group_id);

        $base = GroupMessage::where('group_id', $group_id)
            // Hide messages the viewer has "deleted for me".
            ->whereDoesntHave('deletions', fn ($q) => $q->where('user_id', $authUserId))
            ->with([
                'sender:id,first_name,last_name,avatar,last_activity_at',
                'reads.user:id,first_name,last_name',
                'messageStatus' => fn ($q) => $q->where('user_id', $authUserId),
                'replyTo.sender:id,first_name,last_name,avatar',
                // eager-load blur status for the replied message too
                'replyTo.messageStatus' => fn ($q) => $q->where('user_id', $authUserId),
            ]);

        // --- Cursor (lazy-load) mode: the app opts in by sending `limit`. ---
        // Returns the newest `limit` messages (id desc); `before=<id>` fetches
        // the next older page. One extra row is read to compute `has_more`, then
        // dropped. id is the cursor (monotonic, stable) so paging stays correct
        // even as new messages arrive. See
        // docs/PLAN-chat-lazy-load-pagination-2026-06-22.md.
        if ($request->filled('limit')) {
            $limit = max(1, min((int) $request->input('limit'), 100)); // clamp 1..100
            $before = $request->input('before');
            $hasBefore = $before !== null && $before !== '';

            $query = $base->orderBy('id', 'desc');
            if ($hasBefore) {
                $query->where('id', '<', (int) $before);
            }

            $rows = $query->limit($limit + 1)->get();
            $hasMore = $rows->count() > $limit;
            $messages = $rows->take($limit)->values(); // newest-first

            $this->backfillMissingStatus($messages, $authUserId);
            $this->attachReceipts($messages, $group_id, $authUserId);
            $messages = $this->hideSpentOneTime(
                $this->gateGroupReactions($messages, $group_id, $authUserId),
                $authUserId
            );

            return [
                'mode' => 'cursor',
                'paginator' => null,
                'messages' => $messages,
                'has_more' => $hasMore,
                'before' => $hasBefore ? (int) $before : null,
                'limit' => $limit,
            ];
        }

        // --- Full-thread mode (default): UNCHANGED, so the live app and the
        // existing response contract are untouched. Returns the whole
        // conversation (matches the 1:1 endpoint's per_page=100000). This is the
        // safety net; new clients use the cursor mode above. ---
        $perPage = $request->input('per_page', 100000);

        $paginator = $base->orderBy('created_at', 'asc')->paginate($perPage);

        $this->backfillMissingStatus($paginator->getCollection(), $authUserId);
        $this->attachReceipts($paginator->getCollection(), $group_id, $authUserId);
        $paginator->setCollection($this->hideSpentOneTime(
            $this->gateGroupReactions($paginator->getCollection(), $group_id, $authUserId),
            $authUserId
        ));

        return [
            'mode' => 'full',
            'paginator' => $paginator,
            'messages' => $paginator->getCollection(),
            'has_more' => false,
        ];
    }

    /**
     * React-to-unlock gate (Feature 6). Display-only — it changes which
     * reactions are RETURNED, never how they are captured/sealed/uploaded (the
     * patent flow is untouched).
     *
     * In a group, a member does not see OTHER members' reactions to an original
     * until they have reacted to it themselves. The original's sender always
     * sees every reaction; a member's own reaction is always visible. Each
     * original media message is annotated with `viewer_has_reacted` and, while
     * still locked, `reactions_waiting` (how many hidden reactions await).
     *
     * @param  Collection  $messages  Loaded GroupMessage models.
     * @return Collection The visible subset (withheld reactions removed).
     */
    private function gateGroupReactions($messages, $groupId, int $authUserId)
    {
        // Originals this viewer has already reacted to (whole thread, so paging
        // can't hide the unlock). Flipped for O(1) membership tests.
        $reactedOriginalIds = GroupMessage::where('group_id', $groupId)
            ->where('message_type', 'reaction')
            ->where('sender_id', $authUserId)
            ->pluck('reply_to_message_id')
            ->filter()
            ->unique()
            ->flip();

        // Others' reaction counts per original (the "N waiting" number).
        $waitingCounts = GroupMessage::where('group_id', $groupId)
            ->where('message_type', 'reaction')
            ->where('sender_id', '!=', $authUserId)
            ->whereNotNull('reply_to_message_id')
            ->selectRaw('reply_to_message_id, count(*) as c')
            ->groupBy('reply_to_message_id')
            ->pluck('c', 'reply_to_message_id');

        // Annotate every message with the viewer's unlock state.
        $messages->each(function ($m) use ($authUserId, $reactedOriginalIds, $waitingCounts) {
            $isReaction = $m->message_type === 'reaction';
            $isSender = $m->sender_id == $authUserId;
            $hasReacted = $isReaction || $isSender || $reactedOriginalIds->has($m->id);

            $m->setAttribute('viewer_has_reacted', $hasReacted);
            $m->setAttribute(
                'reactions_waiting',
                $hasReacted ? 0 : (int) ($waitingCounts[$m->id] ?? 0)
            );
        });

        // Withhold another member's reaction until this viewer has unlocked its
        // original (by reacting), unless they are the original's sender.
        return $messages->filter(function ($m) use ($authUserId, $reactedOriginalIds) {
            if ($m->message_type !== 'reaction') {
                return true;
            }
            if ($m->sender_id == $authUserId) {
                return true; // own reaction always visible
            }
            if (($m->replyTo->sender_id ?? null) == $authUserId) {
                return true; // the original's sender sees all reactions to it
            }

            return $reactedOriginalIds->has($m->reply_to_message_id);
        })->values();
    }

    /**
     * Drop the one-time messages this viewer may no longer see: any one-timer
     * sent before they joined (they have no status row), and another member's
     * one-time reaction they already watched. Their own messages and one-time
     * media they opened stay (the app shows "Opened" or the trace).
     *
     * @param  Collection  $messages  Loaded GroupMessage models.
     * @return Collection The visible subset.
     */
    private function hideSpentOneTime($messages, int $authUserId)
    {
        return $messages->filter(function ($m) use ($authUserId) {
            if (! $m->one_time || (int) $m->sender_id === $authUserId) {
                return true;
            }
            $status = $m->messageStatus->first();
            if ($status === null) {
                return false;
            }

            return $m->message_type !== 'reaction'
                || $status->opened_at === null
                || GroupOneTimeMediaService::url($m, $authUserId) !== null;
        })->values();
    }

    /**
     * Backfill the caller's missing `group_message_user_status` rows for the
     * given [$messages] (legacy data predating per-user status tracking), then
     * re-attach the freshly created rows so each message's blur/view state is
     * correct. Shared by the cursor and full-thread fetch paths.
     *
     * @param  Collection  $messages  Loaded GroupMessage models.
     */
    private function backfillMissingStatus($messages, int $authUserId): void
    {
        // Never for a one-timer: a member without a row joined after it was
        // sent and must not see it.
        $missingStatusMessageIds = $messages->filter(function ($message) {
            return $message->messageStatus->isEmpty() && ! $message->one_time;
        })->pluck('id');

        if ($missingStatusMessageIds->isEmpty()) {
            return;
        }

        $now = now();
        $rows = $missingStatusMessageIds->map(function ($msgId) use ($authUserId, $messages, $now) {
            $msg = $messages->firstWhere('id', $msgId);
            $isSender = ($msg->sender_id == $authUserId);
            $isMedia = ! is_null($msg->file);

            return [
                'message_id' => $msgId,
                'user_id' => $authUserId,
                'is_viewed' => $isSender,
                'is_blurred' => ! $isSender && $isMedia && $msg->message_type === 'normal',
                'created_at' => $now,
                'updated_at' => $now,
            ];
        })->toArray();

        // insertOrIgnore — a concurrent insert just gets skipped, never errors.
        GroupMessageUserStatus::insertOrIgnore($rows);

        // Re-attach the freshly created status rows, read back in one query.
        $withoutStatus = $messages->filter(fn ($message) => $message->messageStatus->isEmpty());
        $fresh = GroupMessageUserStatus::whereIn('message_id', $withoutStatus->pluck('id'))
            ->where('user_id', $authUserId)
            ->get()
            ->groupBy('message_id');
        $withoutStatus->each(fn ($message) => $message->setRelation(
            'messageStatus',
            $fresh->get($message->id, new EloquentCollection)
        ));
    }

    /**
     * Work out the receipts of the viewer's own messages on this page (seen by
     * others, seen by all, delivered to all, how many opened a one-timer) in
     * two queries, and put them on each message as the unsaved `receipts`
     * attribute. {@see MessageResource} reads it; without it the
     * resource asks the same questions once per message.
     *
     * @param  Collection  $messages  Loaded GroupMessage models, with `reads` and `replyTo`.
     * @param  int|string  $groupId  The group all of them belong to.
     */
    private function attachReceipts($messages, $groupId, int $authUserId): void
    {
        $own = $messages->filter(fn ($message) => (int) $message->sender_id === $authUserId);
        if ($own->isEmpty()) {
            return;
        }

        // Each member with the time their phone last fetched its chat list.
        $deliveredUpTo = GroupMember::where('group_members.group_id', $groupId)
            ->leftJoin('users', 'users.id', '=', 'group_members.user_id')
            ->pluck('users.delivered_up_to', 'group_members.user_id');
        $others = $deliveredUpTo->keys()->map(fn ($id) => (int) $id)
            ->reject(fn (int $id) => $id === $authUserId)->values();
        // ponytail: every member's row for each own message, as plain rows; sum
        // them in SQL (group by message_id) if a huge thread ever needs it.
        $statuses = GroupMessageUserStatus::whereIn('message_id', $own->pluck('id'))
            ->toBase()
            ->get(['message_id', 'user_id', 'is_viewed', 'opened_at'])
            ->groupBy('message_id');

        foreach ($own as $message) {
            $rows = $statuses->get($message->id, collect());
            $toOthers = $rows->filter(fn ($row) => (int) $row->user_id !== $authUserId);
            if ($message->message_type === 'reaction') {
                // A reaction is seen once the sender of the media it answers saw it.
                $mediaSenderId = $message->replyTo?->sender_id;
                $seenByOthers = $mediaSenderId !== null && $rows->contains(
                    fn ($row) => (int) $row->user_id === (int) $mediaSenderId && $row->is_viewed
                );
            } else {
                $seenByOthers = $toOthers->contains(fn ($row) => (bool) $row->is_viewed);
            }

            $readBy = $message->reads->pluck('user_id')->filter()->map(fn ($id) => (int) $id);
            // Same test as the database's `delivered_up_to >= created_at`.
            $sentAt = $message->created_at->toDateTimeString();
            $deliveredTo = $others->filter(fn (int $id) => $deliveredUpTo[$id] !== null && $deliveredUpTo[$id] >= $sentAt);
            $seenByAll = $others->isNotEmpty()
                && $readBy->reject(fn (int $id) => $id === $authUserId)->unique()->count() >= $others->count();

            $message->setAttribute('receipts', [
                'seen_by_others' => $seenByOthers,
                'seen_by_all' => $seenByAll,
                'delivered_to_all' => $seenByAll || ($others->isNotEmpty()
                    && $readBy->intersect($others)->merge($deliveredTo)->unique()->count() >= $others->count()),
                'opened_of' => [$toOthers->whereNotNull('opened_at')->count(), $toOthers->count()],
            ]);
        }
    }

    /**
     * List the media (file) messages in a group that this viewer may see,
     * newest first.
     *
     * Used by the group's shared-media gallery, which must never show
     * anything the thread itself keeps hidden: a photo or video the viewer
     * has not opened yet stays sealed (opening it is what records their
     * reaction), and another member's reaction stays locked until the viewer
     * has reacted to its original (the same rule as {@see gateGroupReactions()}).
     * Messages the viewer deleted for themselves are left out too. The caller
     * is responsible for confirming the group exists and that the viewer is
     * a member before invoking this method.
     *
     * @param  int  $group_id  The group.
     * @param  int  $viewerId  The member looking at the gallery.
     * @return LengthAwarePaginator The paginated media messages.
     */
    public function messageMedia($group_id, int $viewerId): LengthAwarePaginator
    {
        $perPage = 50;
        // Originals this viewer has reacted to: their reactions are unlocked.
        $unlocked = GroupMessage::where('group_id', $group_id)
            ->where('message_type', 'reaction')
            ->where('sender_id', $viewerId)
            ->whereNotNull('reply_to_message_id')
            ->pluck('reply_to_message_id');

        $messages = GroupMessage::where('group_id', $group_id)
            ->whereNotNull('file')
            // A one-timer in the shared gallery would be a second viewing.
            ->where('one_time', false)
            ->whereDoesntHave('deletions', fn ($q) => $q->where('user_id', $viewerId))
            ->where(function ($q) use ($viewerId, $unlocked) {
                $q->where('sender_id', $viewerId)
                    // Someone else's photo or video: only once opened.
                    ->orWhere(fn ($q) => $q->where('message_type', '!=', 'reaction')
                        ->whereHas('messageStatus', fn ($s) => $s->where('user_id', $viewerId)->where('is_viewed', true)))
                    // Someone else's reaction: to my own photo, or unlocked by reacting.
                    ->orWhere(fn ($q) => $q->where('message_type', 'reaction')
                        ->where(fn ($r) => $r->whereIn('reply_to_message_id', $unlocked)
                            ->orWhereHas('replyTo', fn ($o) => $o->where('sender_id', $viewerId))));
            })
            ->with([
                'sender:id,first_name,last_name,avatar,last_activity_at',
            ])
            ->orderBy('created_at', 'desc')
            ->paginate($perPage);

        return $messages;
    }

    /**
     * Ids of the other members whose phone has $message: they read it, or
     * their app fetched its chat list after it was sent (users.delivered_up_to).
     *
     * @return array<int, int>
     */
    public function deliveredOrReadIds(GroupMessage $message): array
    {
        $others = GroupMember::where('group_id', $message->group_id)
            ->where('user_id', '!=', $message->sender_id)->pluck('user_id');
        $read = GroupMessageRead::where('group_message_id', $message->id)->pluck('user_id');
        $delivered = User::whereIn('id', $others)
            ->where('delivered_up_to', '>=', $message->created_at)->pluck('id');

        return $read->merge($delivered)->map(fn ($id) => (int) $id)
            ->intersect($others->map(fn ($id) => (int) $id))->unique()->values()->all();
    }

    /**
     * WhatsApp's Message info for a group message: who read it and when, and
     * whose phone has it without a read yet. Only its sender may ask.
     *
     * @return array{read_by: array<int, array{id: int, name: string, avatar: string|null, at: string|null}>, delivered_to: array<int, array{id: int, name: string, avatar: string|null}>}
     */
    public function messageInfo(GroupMessage $message): array
    {
        $reads = GroupMessageRead::where('group_message_id', $message->id)
            ->where('user_id', '!=', $message->sender_id)->get()->keyBy('user_id');
        $people = User::whereIn('id', $this->deliveredOrReadIds($message))
            ->get(['id', 'first_name', 'last_name', 'avatar']);
        $person = fn (User $u) => [
            'id' => $u->id,
            'name' => trim($u->first_name.' '.$u->last_name),
            'avatar' => $u->avatar ? asset($u->avatar) : null,
        ];

        return [
            'read_by' => $people->filter(fn ($u) => $reads->has($u->id))
                ->map(fn ($u) => $person($u) + ['at' => $reads[$u->id]->read_at->toIso8601String()])
                ->values()->all(),
            // ponytail: no per-member delivery time; one stamp per user says
            // only that it arrived. Add a deliveries table if times matter.
            'delivered_to' => $people->reject(fn ($u) => $reads->has($u->id))
                ->map($person)->values()->all(),
        ];
    }

    /**
     * Mark all of a group's unread messages as read for the auth user.
     *
     * Creates a `GroupMessageRead` row per previously-unread message
     * (skipping the user's own messages). The caller is responsible for
     * confirming the group exists and that the auth user is a member
     * before invoking this method.
     *
     * @param  int  $group_id  The group.
     * @param  User  $authUser  The authenticated member.
     */
    public function markAsRead($group_id, User $authUser): void
    {
        // Opening the group clears a "mark as unread" dot.
        $this->chatSettings->clearUnread($authUser->id, 'group', (int) $group_id);

        $unreadMessages = GroupMessage::where('group_id', $group_id)
            ->whereDoesntHave('reads', function ($q) use ($authUser) {
                $q->where('user_id', $authUser->id);
            })
            ->where('sender_id', '!=', $authUser->id)
            ->get(['id', 'sender_id']);

        if ($unreadMessages->isEmpty()) {
            return;
        }

        // Read receipts are always on in groups (WhatsApp's rule), so every
        // read is told. Total membership is constant across the group, so
        // "other members" for any message is (total - 1), its sender excluded.
        // ponytail: one reads-count query per newly-read message — fine at
        // group sizes; batch by sender if a huge unread backlog feels slow.
        $totalMembers = GroupMember::where('group_id', $group_id)->count();

        foreach ($unreadMessages as $msg) {
            GroupMessageRead::firstOrCreate([
                'group_message_id' => $msg->id,
                'user_id' => $authUser->id,
            ]);

            // Live text double-check: if this read completes "all other
            // members", tell the sender so their double-check greens without a
            // re-fetch. Non-fatal on broadcast failure.
            $otherMembers = $totalMembers - 1; // exclude the message's sender
            if ($otherMembers <= 0) {
                continue;
            }
            $reads = GroupMessageRead::where('group_message_id', $msg->id)
                ->where('user_id', '!=', $msg->sender_id)
                ->distinct()
                ->count('user_id');
            if ($reads >= $otherMembers) {
                try {
                    broadcast(new GroupMessageReadEvent($msg->id, $msg->sender_id));
                } catch (Throwable $e) {
                    Log::error('GroupMessageReadEvent broadcast failed', [
                        'message_id' => $msg->id,
                        'sender_id' => $msg->sender_id,
                        'error' => $e->getMessage(),
                    ]);
                }
            }
        }
    }

    /**
     * Mark a group media message as viewed (unblur) for the auth user.
     *
     * The per-group leg of the patent flow — it updates only the caller's
     * own `group_message_user_status` row (`is_viewed=true`,
     * `is_blurred=false`), so unblurring is independent per member and
     * does not reveal the media to anyone else.
     *
     * The caller is responsible for confirming the message exists and
     * that the auth user is a member of its group before invoking this
     * method.
     *
     * @param  int  $message_id  The group message viewed.
     * @param  int  $userId  The authenticated user's id.
     * @return GroupMessageUserStatus The updated/created per-user status row.
     */
    public function markAsViewed($message_id, $userId): GroupMessageUserStatus
    {
        // A one-timer opened (media) or played (reaction): its once starts now.
        if (GroupMessage::whereKey($message_id)->value('one_time')) {
            $this->oneTimeMedia->markOpened((int) $message_id, (int) $userId);
        }

        // শুধু এই user-এর নিজের status update হবে — অন্য কারো না
        $status = GroupMessageUserStatus::updateOrCreate(
            [
                'message_id' => $message_id,
                'user_id' => $userId,       // শুধু এই user-এর record
            ],
            [
                'is_viewed' => true,
                'is_blurred' => false,
            ]
        );

        // Tell the message's sender (live) that a member viewed it, so their
        // reaction "watched" dot turns green. Skipped when the viewer is the
        // sender, and withheld when the viewer has read receipts off
        // (reciprocal). Broadcast failure is non-fatal — the view is persisted.
        $message = GroupMessage::select('id', 'group_id', 'sender_id', 'message_type', 'reply_to_message_id')->find($message_id);
        if ($message && (int) $message->sender_id !== (int) $userId) {
            // The reaction "watched" dot must green ONLY when the ORIGINAL
            // media sender watches it — not just any member (any member opening
            // the chat used to mark the reaction viewed, greening the dot
            // falsely). A reaction replies to the media message, so the media
            // sender is that message's sender. Non-reaction media shows no dot,
            // so keep notifying (harmless).
            $notify = true;
            if ($message->message_type === 'reaction') {
                $mediaSenderId = $message->reply_to_message_id
                    ? GroupMessage::whereKey($message->reply_to_message_id)->value('sender_id')
                    : null;
                $notify = $mediaSenderId !== null && (int) $userId === (int) $mediaSenderId;
            }

            // Always on in groups, as WhatsApp. Sent after the answer has
            // gone out: the viewer's app holds the media closed until this
            // call answers, and must not wait for the sender's signal (see
            // ChatService::markAsViewed).
            if ($notify) {
                defer(function () use ($message, $message_id, $userId) {
                    try {
                        broadcast(new GroupMessageViewedEvent(
                            $message->id,
                            $message->group_id,
                            $message->sender_id,
                        ));
                    } catch (Throwable $e) {
                        Log::error('GroupMessageViewedEvent broadcast failed', [
                            'message_id' => $message_id,
                            'viewer_id' => $userId,
                            'error' => $e->getMessage(),
                        ]);
                    }
                }, always: true);
            }
        }

        return $status;
    }

    /**
     * Bulk soft-delete group messages and remove their media files.
     *
     * Deletion is scoped to the given group, so ids belonging to other
     * groups are ignored. The caller is responsible for confirming the
     * group exists and that the auth user belongs to it before invoking
     * this method.
     *
     * @param  array  $messageIds  The message ids to delete.
     * @param  int  $group_id  The group the deletion is scoped to.
     * @param  int|null  $senderId  When given, only this user's own messages
     *                              are deleted (a member who is not an admin);
     *                              null deletes any message (an admin).
     * @return int How many messages were deleted.
     */
    public function deleteMessages(array $messageIds, $group_id, ?int $senderId = null): int
    {
        $query = GroupMessage::whereIn('id', $messageIds)
            ->where('group_id', $group_id)
            ->when($senderId, fn ($own) => $own->where('sender_id', $senderId));
        // Collected before the delete; removed only once the rows are gone.
        $media = (clone $query)->pluck('file');

        $deleted = $query->delete();

        Helper::deleteFiles($media);

        // Gone for everyone now, as in 1:1 chats: every member's open chat
        // reloads. Reuses the one-time event, which old apps already obey.
        if ($deleted > 0) {
            try {
                broadcast(new GroupOneTimeChangedEvent((int) $group_id));
            } catch (Throwable $e) {
                Log::error('Group delete broadcast failed', ['group_id' => $group_id, 'error' => $e->getMessage()]);
            }
        }

        return $deleted;
    }
}
