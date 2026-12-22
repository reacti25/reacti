<?php

namespace App\Http\Resources;

use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * API Resource for a single entry in the unified chat list (V1).
 *
 * Represents either a direct chat or a group chat as a uniform list item.
 * The underlying resource may be a raw query-result array or an object;
 * both are normalized. Used as the item resource inside
 * `PaginatedCollection`.
 */
class CombinedChatResource extends JsonResource
{
    /**
     * Serialize one unified chat-list entry into the API response array.
     *
     * @param  Request  $request  The incoming HTTP request.
     * @return array<string, mixed> Array with keys:
     *                              - `type`: `chat` or `group`
     *                              - `id`, `room_id`, `name`, `avatar`
     *                              - `last_message`: text, or a typed media/
     *                              reaction label, or null
     *                              - `last_message_time`: short relative time or null
     *                              - `last_message_at`: the same moment as an ISO
     *                              8601 UTC time, or null (additive: new apps
     *                              show it as a clock time, old apps ignore it)
     *                              - `is_active`: presence flag (false default)
     *                              - `member_count`: group size, null for direct chats
     *                              - `unread_count`: unseen messages, 0 default
     */
    public function toArray($request)
    {
        // Handle array and object — normalize raw query rows into objects.
        $data = is_array($this->resource) ? (object) $this->resource : $this->resource;

        return [
            'type' => $data->type,
            'id' => $data->id,
            'room_id' => $data->room_id ?? null,
            'name' => $data->name,
            'avatar' => $data->avatar,
            // A typed media/reaction label wins over a caption; else the text.
            'last_message' => $this->previewLabel($data),
            'last_message_time' => $data->last_message_time
                ? Carbon::parse($data->last_message_time)->diffForHumans(short: true)
                : null,
            // Additive: the exact moment, so the app can show "10:04 PM",
            // "Yesterday" or a weekday in the phone's own clock style, as
            // in the chat itself, instead of a "21m ago" that goes stale.
            'last_message_at' => $data->last_message_time
                ? Carbon::parse($data->last_message_time)->utc()->toIso8601ZuluString()
                : null,
            'is_active' => $data->is_active ?? false,
            'member_count' => $data->member_count ?? null,
            // Additive (Phase 4): unseen-message count per conversation. Old
            // clients ignore it; new clients default a missing value to 0.
            'unread_count' => $data->unread_count ?? 0,
            // Additive: muted (a small icon, no sound) and marked as unread.
            'muted' => (bool) ($data->muted ?? false),
            'marked_unread' => (bool) ($data->marked_unread ?? false),
        ];
    }

    /**
     * Derive the chat-list subtitle for a conversation's last message.
     *
     * A photo, video or reaction is labelled as one even when it carries a
     * caption, so a captioned sealed photo still reads as a photo and the
     * list never shows the caption before the photo is opened (see
     * [mediaLabel]). Plain text previews its text. Any other attachment
     * previews its caption, or the generic file placeholder without one.
     * In a group, a message from someone else starts with their first name
     * ("Maya: 📷 Photo"), as WhatsApp does. Returns null when there is no
     * last message.
     *
     * @param  object  $data  The normalized last-message row.
     * @return string|null The subtitle label, or null when empty.
     */
    private function previewLabel($data): ?string
    {
        // An emoji newer than the last message, as WhatsApp shows it.
        if (($data->last_emoji ?? null) !== null) {
            return $data->last_emoji;
        }
        $text = ($data->last_message ?? '') !== '' ? $data->last_message : null;
        $file = $data->last_message_file ?? null;
        $label = $file
            ? $this->mediaLabel($data, $file) ?? $text ?? '📎 File attachment'
            : $text;
        $sender = trim((string) ($data->last_message_sender ?? ''));

        return $label !== null && $sender !== '' ? "{$sender}: {$label}" : $label;
    }

    /**
     * Label a photo, video or reaction by what it means for this viewer.
     *
     *   - received media not opened yet → "🔒 Sealed photo" / "🔒 Sealed video"
     *   - received media opened → "📷 Photo" / "🎬 Video"
     *   - my media in a one-to-one chat, opened by the other person →
     *     "👀 Opened your photo" / "👀 Opened your video"
     *   - my media otherwise → "📷 Photo sent" / "🎬 Video sent"
     *   - a reaction back to me not watched yet → "🤭 Reaction back"
     *   - one watched → "🤭 Reaction"; my own → "🤭 You reacted"
     *
     * ponytail: no "· M:SS" duration suffix — video duration isn't stored
     * on the message. Add it here once a duration column lands.
     *
     * @param  object  $data  The normalized last-message row.
     * @param  string  $file  The last message's file path or URL.
     * @return string|null The label, or null when the file is neither a
     *                     reaction, a photo nor a video.
     */
    private function mediaLabel($data, string $file): ?string
    {
        $received = (bool) ($data->last_message_received ?? false);
        $viewed = (bool) ($data->last_message_viewed ?? false);

        if (($data->last_message_type ?? 'normal') === 'reaction') {
            if (! $received) {
                return '🤭 You reacted';
            }

            return $viewed ? '🤭 Reaction' : '🤭 Reaction back';
        }

        $extension = strtolower(pathinfo(parse_url($file, PHP_URL_PATH) ?? $file, PATHINFO_EXTENSION));
        $videoExtensions = ['mp4', 'mov', 'avi', 'mkv', 'flv', 'wmv', 'webm', '3gp', 'mpeg'];
        $imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'svg', 'heic', 'heif'];

        $isVideo = in_array($extension, $videoExtensions, true);
        if (! $isVideo && ! in_array($extension, $imageExtensions, true)) {
            return null;
        }
        $kind = $isVideo ? 'video' : 'photo';

        if ($received) {
            return $viewed ? ($isVideo ? '🎬 Video' : '📷 Photo') : "🔒 Sealed {$kind}";
        }
        // My own media: in a one-to-one chat "viewed" is the other person
        // having opened it. A group's view state is per member, so there
        // it simply reads as sent.
        if ($viewed && ($data->type ?? null) === 'single') {
            return "👀 Opened your {$kind}";
        }

        return $isVideo ? '🎬 Video sent' : '📷 Photo sent';
    }

    /**
     * Format a timestamp into a compact human-readable string.
     *
     * Currently unused by `toArray()`; kept as a helper that yields a
     * terse label (e.g. `3h`) with the trailing `ago`/`from now` stripped.
     *
     * @param  mixed  $time  A parseable timestamp, or null.
     * @return string|null The compact relative time, or null when no input.
     */
    private function getShortTime($time)
    {
        if (! $time) {
            return null;
        }

        $carbonTime = Carbon::parse($time);

        // Return compact human-readable time
        $diff = $carbonTime->diffForHumans([
            'parts' => 1,     // show only 1 part (e.g., "3h" instead of "3 hours 2 minutes")
            'short' => true,  // use short format like "3h" instead of "3 hours ago"
        ]);

        // Remove "ago"/"from now" if you want even shorter
        return str_replace([' ago', ' from now'], '', $diff);
    }
}
