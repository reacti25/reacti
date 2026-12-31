<?php

namespace App\Http\Resources;

use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\MessageEmoji;
use App\Services\GroupMessageService;
use App\Services\GroupOneTimeMediaService;
use App\Services\OneTimeMediaService;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;

/**
 * API Resource for a single group message (`GroupMessage`).
 *
 * Serializes a group message with its sender, group and an optional
 * eager-loaded reply. The per-user blur/view state is resolved from the
 * viewer's `GroupMessageUserStatus` row so each recipient sees their own
 * blur state — central to the patent-protected blur flow. An optional
 * `$type` (e.g. `broadcast`) passed at construction time overrides how
 * `is_blurred`/`is_viewed` are computed.
 *
 * Returned by the group chat controllers when fetching or sending group
 * messages.
 *
 * @property Carbon|null $edited_at Proxied from the wrapped GroupMessage model.
 * @property int|null $forwarded_from Proxied from the wrapped GroupMessage model.
 * @property string|null $file Proxied from the wrapped GroupMessage model.
 * @property Collection<int, MessageEmoji>|null $emojis Proxied from the wrapped GroupMessage model.
 * @property bool|null $one_time Proxied from the wrapped GroupMessage model.
 * @property Carbon|null $one_time_screenshot_at Proxied from the wrapped GroupMessage model.
 * @property Carbon|null $one_time_erased_at Proxied from the wrapped GroupMessage model.
 * @property int|null $one_time_reacted Proxied from the wrapped GroupMessage model.
 * @property int|null $one_time_recipients Proxied from the wrapped GroupMessage model.
 * @property int|null $media_offset_ms Proxied from the wrapped GroupMessage model.
 */
class MessageResource extends JsonResource
{
    /**
     * Optional render mode (e.g. `broadcast`) influencing blur computation.
     *
     * @var string|null
     */
    protected $type;

    /**
     * Build the resource, capturing the optional render mode.
     *
     * @param  mixed  $resource  The `GroupMessage` model being wrapped.
     * @param  string|null  $type  Render mode; `broadcast` forces a blurred
     *                             payload regardless of per-user status.
     */
    public function __construct($resource, $type = null)
    {
        parent::__construct($resource);
        $this->type = $type;
    }

    /**
     * Serialize the group message into the API response array.
     *
     * Resolves the viewer-specific blur/view flags: `broadcast` mode is
     * always blurred, `reaction` messages are never blurred, and the
     * default case reads the viewer's `GroupMessageUserStatus` row
     * (preferring the eager-loaded relation to avoid N+1 queries).
     *
     * @param  Request  $request  The incoming HTTP request.
     * @param  string|null  $type  Unused; render mode comes
     *                             from the constructor.
     * @return array<string, mixed> Array with keys:
     *                              - `id`, `group_id`, `sender_id`
     *                              - `text`, `file`, `status`
     *                              - `is_blurred`/`is_viewed`: per-viewer blur state
     *                              - `message_type`: normal vs reaction (default `normal`)
     *                              - `created_at`: relative timestamp
     *                              - `media_type`: detected from file extension
     *                              - `reply_to`: nested replied message with its own
     *                              per-viewer blur state (only when loaded)
     *                              - `sender`: nested sender profile
     *                              - `group`: nested group (id, name, avatar)
     */
    public function toArray(Request $request, $type = null): array
    {
        $userId = auth('api')->id();

        // Read the Eloquent timestamp once (used for both the human-readable
        // and the machine-readable send time below).
        $createdAt = $this->created_at;

        // FIX #4: Preloaded relation use করো — fresh DB query নয়
        // messageStatus eager loaded হলে সেখান থেকে নাও (N+1 avoid)
        // messageStatus load করার সময় user_id filter করা ছিল, তাই first() ই সেই user-এরটা
        if ($this->relationLoaded('messageStatus')) {
            $status = $this->messageStatus->first();
        } else {
            // Fallback: relation load না থাকলে direct query (যেমন editMessage response-এ)
            $status = GroupMessageUserStatus::where('message_id', $this->id)
                ->where('user_id', $userId)
                ->first();
        }
        // Resolve the viewer-facing blur/view flags by render mode. Reaction is
        // checked FIRST so it wins even on the broadcast leg: a reaction is the
        // recipient's own captured response, never sealed media. Previously the
        // `broadcast` branch forced is_blurred=1 for everything, so group
        // reactions arrived sealed and had to be tapped open like normal media
        // (1:1 was fine — it broadcasts via ChatResource, not this one).
        if ($this->message_type === 'reaction') {
            // Reaction messages are never blurred or marked viewed.
            $is_blurred = 0;
            $is_viewed = 0;
        } elseif ($this->type === 'broadcast') {
            // Broadcast payloads for normal media are always delivered blurred.
            $is_blurred = 1;
            $is_viewed = $status ? (int) $status->is_viewed : false;
        } else {
            // default case (যেমন normal API response)

            $is_blurred = $status ? (int) $status->is_blurred : true;
            $is_viewed = $status ? (int) $status->is_viewed : false;
        }

        // "Seen by others": for the auth user's OWN message, whether ANY other
        // member has viewed it. Drives the sender's reaction "watched" dot in
        // groups (the recipient-side is_viewed above is per-viewer and can't tell
        // the sender that). Computed only for own messages.
        // The thread works these out for the whole page at once and leaves them
        // on the message as `receipts` (GroupMessageService::attachReceipts);
        // a single message (send, edit) has none and is asked about here.
        $message = $this->resource;
        $receipts = $message->getAttribute('receipts');
        $seen_by_others = $receipts['seen_by_others'] ?? false;
        $seen_by_all = $receipts['seen_by_all'] ?? false;
        $delivered_to_all = $receipts['delivered_to_all'] ?? false;
        if ($receipts === null && (int) $message->sender_id === (int) $userId) {
            if ($this->message_type === 'reaction') {
                // Reaction "watched" dot greens ONLY when the ORIGINAL media
                // sender watched it — not just any member. The reaction replies
                // to the media message, so the media sender is that message's
                // sender.
                $mediaSenderId = $message->reply_to_message_id
                    ? GroupMessage::whereKey($message->reply_to_message_id)->value('sender_id')
                    : null;
                $seen_by_others = $mediaSenderId !== null
                    && GroupMessageUserStatus::where('message_id', $message->id)
                        ->where('user_id', $mediaSenderId)
                        ->where('is_viewed', true)
                        ->exists();
            } else {
                // Any other member viewed it → drives the reaction "watched" dot.
                $seen_by_others = GroupMessageUserStatus::where('message_id', $message->id)
                    ->where('user_id', '!=', $userId)
                    ->where('is_viewed', true)
                    ->exists();
            }

            // ALL other members read it → drives the text double-check. Reads
            // are written when a member opens the group ({@see markAsRead}).
            $otherMembers = GroupMember::where('group_id', $message->group_id)
                ->where('user_id', '!=', $userId)
                ->count();
            if ($otherMembers > 0) {
                $reads = GroupMessageRead::where('group_message_id', $message->id)
                    ->where('user_id', '!=', $userId)
                    ->distinct()
                    ->count('user_id');
                $seen_by_all = $reads >= $otherMembers;
                // Two grey ticks once every other member's phone has it (see
                // GroupMessageService::messageInfo for the same rule).
                $delivered_to_all = $seen_by_all
                    || count(app(GroupMessageService::class)->deliveredOrReadIds($message)) >= $otherMembers;
            }
        }

        // The sender's own live one-timer counts its openings ("opened by 2 of
        // 5"); once erased, the trace keeps the stored counts.
        $openedOf = $this->one_time
            && (int) $this->resource->sender_id === (int) $userId
            && $this->message_type !== 'reaction'
            && $this->one_time_erased_at === null
            ? ($receipts['opened_of'] ?? GroupOneTimeMediaService::openedOf($this->resource))
            : null;

        $row = [
            'id' => $this->id,
            'group_id' => (int) $this->group_id,
            'sender_id' => (int) $this->sender_id,
            'text' => $this->text,
            'file' => $this->mediaUrl($userId),
            'status' => $this->status,
            // Additive: true once the sender has edited this message. Derived
            // from edited_at; old apps ignore the unknown key.
            'is_edited' => $this->edited_at !== null,
            // Additive: true when this message was forwarded (drives the
            // "Forwarded" label). Old apps ignore the unknown key.
            'is_forwarded' => $this->forwarded_from !== null,

            // Per-user blur/view state — correctly isolated
            'is_blurred' => $is_blurred,
            'is_viewed' => $is_viewed,
            // Additive: did any other member view this (own) message? Old apps ignore it.
            'seen_by_others' => $seen_by_others,
            // Additive: have ALL other members read it? (text double-check)
            'seen_by_all' => $seen_by_all,
            // Additive: on every other member's phone (two grey ticks).
            'delivered_to_all' => $delivered_to_all,
            // Additive: WhatsApp-style emoji on this message (one per person).
            'emojis' => MessageEmoji::present($this->emojis ?? []),

            'message_type' => $this->message_type ?? 'normal',
            // Additive: where the media was when this reaction's recording
            // began ("watch together"). Null when not measured; old apps
            // ignore it.
            'media_offset_ms' => $this->media_offset_ms,
            // React-to-unlock (Feature 6): whether the viewer has unlocked this
            // original's reactions, and how many are still hidden ("N waiting").
            // Set only for group messages by GroupMessageService::gateGroupReactions;
            // absent → getAttribute returns null → false/0 (harmless for 1:1).
            // Additive; old clients ignore them. getAttribute (not the magic
            // property) so static analysis doesn't flag an undefined property.
            'viewer_has_reacted' => (bool) $this->resource->getAttribute('viewer_has_reacted'),
            'reactions_waiting' => (int) $this->resource->getAttribute('reactions_waiting'),
            'created_at' => $createdAt?->diffForHumans(),
            // Additive: machine-readable send time (ISO-8601) so the client can
            // hide "Edit" once the 10-minute window has passed. Old apps ignore it.
            'created_at_utc' => $createdAt?->toIso8601String(),
            'media_type' => $this->resolveMediaType($this->file),

            // One-time media (GroupOneTimeMediaService). Additive; old apps
            // ignore them. The counts are set once the exchange was erased and
            // feed its trace ("One-time photo · 5 of 7 reacted").
            'is_one_time' => (bool) $this->one_time,
            'one_time_screenshot' => $this->one_time_screenshot_at !== null,
            'one_time_erased' => $this->one_time_erased_at !== null,
            'one_time_reacted' => $this->one_time_reacted,
            'one_time_recipients' => $openedOf[1] ?? $this->one_time_recipients,
            'one_time_opened' => $openedOf[0] ?? null,

            // 'reply_to' => $this->whenLoaded('replyTo', function () use ($is_blurred) {
            //     $replied = $this->replyTo;
            //     if (!$replied) return null;

            //     return [
            //         'id'         => $replied->id,
            //         'sender_id'  => (int) $replied->sender_id,
            //         'text'       => $replied->text,
            //         'file'       => $replied->file ? asset($replied->file) : null,
            //         'media_type' => $this->resolveMediaType($replied->file),
            //         'is_blurred'   =>  $is_blurred ? 0 : 1, // reply message blur state should be same as current message for consistency
            //         'sender'     => [
            //             'id'         => $replied->sender->id ?? null,
            //             'first_name' => $replied->sender->first_name ?? null,
            //             'last_name'  => $replied->sender->last_name ?? null,
            //             'avatar'     => isset($replied->sender->avatar) && $replied->sender->avatar
            //                 ? asset($replied->sender->avatar)
            //                 : asset('default/default_image.jpg'),
            //         ],
            //     ];
            // }),

            // Reply block — only emitted when the `replyTo` relation is loaded.
            'reply_to' => $this->whenLoaded('replyTo', function () use ($userId) {
                $replied = $this->replyTo;
                if (! $replied) {
                    return null;
                }

                // Fetch the actual blur status of the replied message for this user
                // Use eager-loaded relation if available, else fall back to DB query
                if ($replied->relationLoaded('messageStatus')) {
                    $repliedStatus = $replied->messageStatus->first();
                } else {
                    $repliedStatus = GroupMessageUserStatus::where('message_id', $replied->id)
                        ->where('user_id', $userId)
                        ->first();
                }

                // Determine blur: use DB status if exists, otherwise infer from message properties
                $replyIsBlurred = $repliedStatus
                    ? (int) $repliedStatus->is_blurred
                    : (int) ($replied->file && $replied->message_type === 'normal');

                return [
                    'id' => $replied->id,
                    'sender_id' => (int) $replied->sender_id,
                    'text' => $replied->text,
                    // A one-timer is never shown as a quote: a thumbnail next
                    // to the reply would be a second viewing.
                    'file' => $replied->file && ! $replied->one_time ? asset($replied->file) : null,
                    'media_type' => $this->resolveMediaType($replied->file),
                    'is_blurred' => $replyIsBlurred,
                    'sender' => [
                        'id' => $replied->sender->id ?? null,
                        'first_name' => $replied->sender->first_name ?? null,
                        'last_name' => $replied->sender->last_name ?? null,
                        'avatar' => isset($replied->sender->avatar) && $replied->sender->avatar
                            ? asset($replied->sender->avatar)
                            : asset('default/default_image.jpg'),
                    ],
                ];
            }),

            'sender' => [
                'id' => $this->sender->id ?? null,
                'first_name' => $this->sender->first_name ?? null,
                'last_name' => $this->sender->last_name ?? null,
                'avatar' => isset($this->sender->avatar) && $this->sender->avatar
                    ? asset($this->sender->avatar)
                    : asset('default/default_image.jpg'),
            ],

            'group' => [
                'id' => $this->group->id ?? null,
                'name' => $this->group->name ?? null,
                'avatar' => isset($this->group->avatar) && $this->group->avatar
                    ? asset($this->group->avatar)
                    : asset('default/default_image.jpg'),
            ],
        ];

        // A broadcast is one payload for every member's phone, old and new.
        return $this->type !== 'broadcast' && OneTimeMediaService::clientShowsOneTime()
            ? $row
            : OneTimeMediaService::forOlderApps($row);
    }

    /**
     * The media link for [$viewerId]. A one-time file gets that member's own
     * signed link, or null once they may not see it. A broadcast is one
     * payload for every member, so it carries no one-time link: the app
     * reloads the chat for its own.
     */
    private function mediaUrl(?int $viewerId): ?string
    {
        if (! $this->file) {
            return null;
        }
        if (! $this->one_time) {
            return asset($this->file);
        }

        return $this->type === 'broadcast' || $viewerId === null
            ? null
            : GroupOneTimeMediaService::url($this->resource, $viewerId);
    }

    /**
     * Map a file path's extension to a coarse media category.
     *
     * @param  string|null  $file  The stored file path, or null.
     * @return string|null One of `image`, `video`, `audio`, `document`,
     *                     `archive`, or `file`; null when no file given.
     */
    protected function resolveMediaType(?string $file): ?string
    {
        if (! $file) {
            return null;
        }

        $extension = strtolower(pathinfo($file, PATHINFO_EXTENSION));

        return match (true) {
            in_array($extension, ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'svg', 'ico', 'heif', 'heic', 'tiff', 'raw']) => 'image',
            in_array($extension, ['mp4', 'mov', 'avi', 'mkv', 'flv', 'wmv', 'webm', '3gp', 'mpeg', 'mpg']) => 'video',
            in_array($extension, ['mp3', 'wav', 'ogg', 'aac', 'm4a', 'flac', 'wma']) => 'audio',
            in_array($extension, ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf', 'csv']) => 'document',
            in_array($extension, ['zip', 'rar', '7z', 'tar', 'gz']) => 'archive',
            default => 'file',
        };
    }
}
