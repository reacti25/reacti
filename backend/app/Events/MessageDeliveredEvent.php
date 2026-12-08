<?php

namespace App\Events;

use App\Events\Concerns\BroadcastsToConfiguredConnections;
use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Foundation\Events\Dispatchable;
use Illuminate\Queue\SerializesModels;

/**
 * Broadcast when a user's app has received the messages waiting for them in
 * a room, so the sender's single grey tick turns into two grey ticks (the
 * WhatsApp "delivered" state). Read still follows, with {@see MessageReadEvent}.
 *
 * Broadcasts on the private channel `chat-room.{roomId}` as
 * `MessageDeliveredEvent`, synchronously like the other chat events, since
 * staging runs no queue worker.
 */
class MessageDeliveredEvent implements ShouldBroadcastNow
{
    use BroadcastsToConfiguredConnections, Dispatchable, SerializesModels;

    /**
     * @param  int  $roomId  The room whose messages were delivered.
     * @param  int  $userId  The user whose app received them.
     */
    public function __construct(public int $roomId, public int $userId) {}

    /**
     * @return array<int, PrivateChannel>
     */
    public function broadcastOn(): array
    {
        return [new PrivateChannel('chat-room.'.$this->roomId)];
    }

    /**
     * @return string The client-side event name.
     */
    public function broadcastAs(): string
    {
        return 'MessageDeliveredEvent';
    }
}
