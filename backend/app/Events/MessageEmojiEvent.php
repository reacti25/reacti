<?php

namespace App\Events;

use App\Events\Concerns\BroadcastsToConfiguredConnections;
use App\Models\GroupMember;
use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Foundation\Events\Dispatchable;
use Illuminate\Queue\SerializesModels;

/**
 * Someone put, changed or took off an emoji on a message: the open chats
 * redraw its chips. A 1:1 chat hears it on its room; a group on each
 * member's own group channel.
 */
class MessageEmojiEvent implements ShouldBroadcastNow
{
    use BroadcastsToConfiguredConnections, Dispatchable, SerializesModels;

    /**
     * @param  string  $type  single | group
     * @param  int  $chatId  The room id (single) or the group id (group).
     * @param  array<int, array{user_id: int, name: string, emoji: string}>  $emojis  All emoji now on the message.
     */
    public function __construct(
        public string $type,
        public int $chatId,
        public int $messageId,
        public array $emojis,
    ) {}

    public function broadcastOn(): array
    {
        if ($this->type === 'single') {
            return [new PrivateChannel('chat-room.'.$this->chatId)];
        }

        return GroupMember::where('group_id', $this->chatId)
            ->pluck('user_id')
            ->map(fn ($userId) => new PrivateChannel('group-message.'.$userId))
            ->all();
    }

    public function broadcastAs(): string
    {
        return 'MessageEmojiEvent';
    }
}
