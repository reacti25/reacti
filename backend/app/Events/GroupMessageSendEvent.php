<?php

namespace App\Events;

use App\Events\Concerns\BroadcastsToConfiguredConnections;
use App\Http\Resources\MessageResource;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use Illuminate\Broadcasting\InteractsWithSockets;
use Illuminate\Broadcasting\PrivateChannel;
use Illuminate\Contracts\Broadcasting\ShouldBroadcastNow;
use Illuminate\Foundation\Events\Dispatchable;
use Illuminate\Queue\SerializesModels;
use Illuminate\Support\Facades\Log;

/**
 * Broadcast event fired when a new message is sent in a group chat.
 *
 * Dispatched after a group message is persisted so every member's client
 * receives the message live. Implements {@see ShouldBroadcastNow} so the
 * push happens synchronously without waiting on a queue worker.
 *
 * Unlike a fixed channel, this event fans out to one private channel per
 * group member — `group-message.{userId}` — and carries the message as a
 * {@see MessageResource}. Verbose logging is emitted to aid debugging of
 * group fan-out delivery issues.
 */
class GroupMessageSendEvent implements ShouldBroadcastNow
{
    use BroadcastsToConfiguredConnections, Dispatchable, InteractsWithSockets, SerializesModels;

    /** @var mixed The group message model being broadcast. */
    public $message;

    /** @var array<int, int>|null Members to reach; null means every member. */
    public ?array $userIds;

    /** @var bool Send the message without its media link. */
    public bool $withoutMedia;

    /**
     * Create a new event instance.
     *
     * Logs the message/group/sender IDs so group broadcast activity can
     * be traced in the application log.
     *
     * @param  mixed  $message  The persisted group message model.
     * @param  array<int, int>|null  $userIds  Members to reach; null for all.
     * @param  bool  $withoutMedia  Leave out the media link (see {@see sendToMembers()}).
     */
    public function __construct($message, ?array $userIds = null, bool $withoutMedia = false)
    {
        $this->message = $message;
        $this->userIds = $userIds;
        $this->withoutMedia = $withoutMedia;
        Log::info('Broadcasting group message event', [
            'message_id' => $this->message->id,
            'group_id' => $this->message->group_id,
            'sender_id' => $this->message->sender_id,
        ]);
    }

    /**
     * Get the channels the event should broadcast on.
     *
     * Broadcasts to all group members privately: builds one
     * `group-message.{userId}` private channel per member (including the
     * sender, so their own session updates too). Returns an empty array
     * if the group can no longer be resolved.
     *
     * @return array<int, PrivateChannel>
     */
    public function broadcastOn(): array
    {
        $channels = [];
        // Eager-load members so each one gets a dedicated private channel.
        $group = $this->message->group()->with('members')->first();

        if ($group) {
            Log::info('Broadcasting to group members', [
                'group_id' => $group->id,
                'total_members' => $group->members->count(),
            ]);

            foreach ($group->members as $member) {
                if ($this->userIds !== null && ! in_array($member->user_id, $this->userIds)) {
                    continue;
                }
                $channelName = "group-message.{$member->user_id}";
                $channels[] = new PrivateChannel($channelName);

                Log::info('Adding channel', [
                    'user_id' => $member->user_id,
                    'channel' => $channelName,
                    'is_sender' => $member->user_id == $this->message->sender_id,
                ]);
            }
        }

        Log::info('Total channels', ['count' => count($channels), 'channels' => array_map(function ($ch) {
            return $ch->name;
        }, $channels)]);

        return $channels;
    }

    /**
     * Get the data to broadcast.
     *
     * Wraps the message in a {@see MessageResource} using the `broadcast`
     * variant so the client receives the same shape as the REST API.
     *
     * @return array Payload with a `message` resource.
     */
    public function broadcastWith(): array
    {
        $message = new MessageResource($this->message, 'broadcast');
        if (! $this->withoutMedia) {
            return ['message' => $message];
        }

        // The app still needs the rest to count the reaction as waiting.
        return ['message' => array_merge($message->resolve(), ['file' => null])];
    }

    /**
     * Send a new group message live to the other members.
     *
     * A member sees another member's reaction only after reacting to the
     * same original (GroupMessageService::gateGroupReactions), so a reaction
     * goes with its video only to the original's sender, the reacting member
     * and members who already reacted. The rest get it without the video,
     * which their app counts as one more reaction waiting.
     *
     * @param  mixed  $message  The persisted group message model.
     */
    public static function sendToMembers($message): void
    {
        $originalId = $message->message_type === 'reaction' ? $message->reply_to_message_id : null;
        if (! $originalId) {
            broadcast(new self($message))->toOthers();

            return;
        }

        $unlocked = GroupMessage::where('group_id', $message->group_id)
            ->where('message_type', 'reaction')
            ->where('reply_to_message_id', $originalId)
            ->pluck('sender_id')
            ->push(GroupMessage::whereKey($originalId)->value('sender_id'))
            ->filter()
            ->unique();
        $locked = GroupMember::where('group_id', $message->group_id)
            ->whereNotIn('user_id', $unlocked)
            ->pluck('user_id');

        broadcast(new self($message, $unlocked->values()->all()))->toOthers();
        if ($locked->isNotEmpty()) {
            broadcast(new self($message, $locked->all(), withoutMedia: true))->toOthers();
        }
    }

    /**
     * The event's broadcast name.
     *
     * No override is provided, so the default fully-qualified class name
     * is used as the client-side event name.
     */
}
