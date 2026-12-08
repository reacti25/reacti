<?php

namespace App\Services;

use App\Models\ChatSetting;
use Illuminate\Support\Carbon;

/**
 * Per-chat settings, as WhatsApp has them: mute for 8 hours, 1 week or
 * always, and "mark as unread" (a dot for yourself only; nothing is sent to
 * the friend, and opening the chat clears it).
 *
 * A chat is keyed `single:<friend user id>` or `group:<group id>`.
 */
class ChatSettingsService
{
    /** The mute choices WhatsApp offers. */
    public const MUTE_CHOICES = ['8h', '1w', 'always', 'off'];

    /**
     * Change one chat's settings for $userId. Null leaves a setting as it is.
     *
     * @param  string  $type  single | group
     * @param  string|null  $mute  8h | 1w | always | off
     */
    public function update(int $userId, string $type, int $chatId, ?string $mute, ?bool $unread): ChatSetting
    {
        $row = ChatSetting::firstOrNew(['user_id' => $userId, 'chat_type' => $type, 'chat_id' => $chatId]);
        if ($mute !== null) {
            $row->muted_until = match ($mute) {
                '8h' => now()->addHours(8),
                '1w' => now()->addWeek(),
                // ponytail: "always" is a far date, so one column covers all three.
                'always' => Carbon::create(2999, 1, 1),
                default => null,
            };
        }
        if ($unread !== null) {
            $row->marked_unread = $unread;
        }
        $row->save();

        return $row;
    }

    /** Opening a chat clears its "mark as unread" dot. */
    public function clearUnread(int $userId, string $type, int $chatId): void
    {
        ChatSetting::where(['user_id' => $userId, 'chat_type' => $type, 'chat_id' => $chatId])
            ->update(['marked_unread' => false]);
    }

    /** Whether $userId has muted this chat right now. */
    public function isMuted(int $userId, string $type, int $chatId): bool
    {
        return ChatSetting::where(['user_id' => $userId, 'chat_type' => $type, 'chat_id' => $chatId])
            ->where('muted_until', '>', now())->exists();
    }

    /**
     * Every chat $userId has muted now or marked unread, as `type:id` keys.
     *
     * @return array{muted: array<string, true>, unread: array<string, true>}
     */
    public function keysFor(int $userId): array
    {
        $out = ['muted' => [], 'unread' => []];
        foreach (ChatSetting::where('user_id', $userId)->get() as $row) {
            $key = $row->chat_type.':'.$row->chat_id;
            if ($row->muted_until?->isFuture()) {
                $out['muted'][$key] = true;
            }
            if ($row->marked_unread) {
                $out['unread'][$key] = true;
            }
        }

        return $out;
    }
}
