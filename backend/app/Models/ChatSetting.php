<?php

namespace App\Models;

use App\Services\ChatSettingsService;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;

/**
 * One user's settings for one chat: muted until when, and "mark as unread".
 * See {@see ChatSettingsService}.
 *
 * @property int $user_id
 * @property string $chat_type single | group
 * @property int $chat_id The friend's user id, or the group id.
 * @property Carbon|null $muted_until
 * @property bool $marked_unread
 */
class ChatSetting extends Model
{
    protected $fillable = ['user_id', 'chat_type', 'chat_id', 'muted_until', 'marked_unread'];

    protected $casts = [
        'muted_until' => 'datetime',
        'marked_unread' => 'boolean',
    ];
}
