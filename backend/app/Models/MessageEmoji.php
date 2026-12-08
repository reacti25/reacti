<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * One person's emoji on one message (WhatsApp's reactions).
 *
 * @property int $id
 * @property string $message_type single | group
 * @property int $message_id
 * @property int $user_id
 * @property string $emoji
 */
class MessageEmoji extends Model
{
    protected $table = 'message_emojis';

    protected $fillable = ['message_type', 'message_id', 'user_id', 'emoji'];

    /** The person who chose it. */
    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    /**
     * The emoji on a message as the app reads them.
     *
     * @param  iterable<MessageEmoji>  $rows
     * @return array<int, array{user_id: int, name: string, emoji: string}>
     */
    public static function present(iterable $rows): array
    {
        $out = [];
        foreach ($rows as $row) {
            $out[] = [
                'user_id' => $row->user_id,
                'name' => trim(($row->user->first_name ?? '').' '.($row->user->last_name ?? '')),
                'emoji' => $row->emoji,
            ];
        }

        return $out;
    }
}
