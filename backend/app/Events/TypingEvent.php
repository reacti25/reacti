<?php

namespace App\Events;

use App\Events\Concerns\BroadcastsToConfiguredConnections;
use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Foundation\Events\Dispatchable;
use Illuminate\Queue\SerializesModels;

/**
 * "typing…": someone is writing to this user, in a 1:1 chat (groupId null)
 * or a group. Sent to each receiver's own channel, the one the chat list
 * already listens on, so both the list row and the open chat can show it.
 * The app sends one at most every few seconds and shows it for a few.
 */
class TypingEvent implements ShouldBroadcastNow
{
    use BroadcastsToConfiguredConnections, Dispatchable, SerializesModels;

    /**
     * @param  int  $receiverId  Whose screen shows it.
     * @param  int  $senderId  Who is typing.
     * @param  string  $senderName  First name, for "Dana is typing…" in groups.
     * @param  int|null  $groupId  The group, or null for a 1:1 chat.
     */
    public function __construct(
        public int $receiverId,
        public int $senderId,
        public string $senderName,
        public ?int $groupId = null,
    ) {}

    /**
     * @return array<int, PrivateChannel>
     */
    public function broadcastOn(): array
    {
        return [new PrivateChannel('chat-receiver.'.$this->receiverId)];
    }

    /** @return string The client-side event name. */
    public function broadcastAs(): string
    {
        return 'TypingEvent';
    }
}
