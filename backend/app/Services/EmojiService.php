<?php

namespace App\Services;

use App\Events\MessageEmojiEvent;
use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMessage;
use App\Models\MessageEmoji;
use App\Models\User;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * WhatsApp's emoji reactions: one emoji per person per message, on text,
 * photos and reaction videos, in 1:1 chats and groups. Never on one-time
 * media (nothing of it stays). Only the message's author is told.
 */
class EmojiService
{
    /** Why a change was refused, as the HTTP code the controller returns. */
    public const NOT_FOUND = 404;

    public const NOT_FRIENDS = 403;

    public const ONE_TIME = 422;

    public function __construct(
        private readonly FriendService $friends,
        private readonly Notifier $notifier,
    ) {}

    /**
     * Put $emoji on the message for $user (replacing theirs), or take it off
     * when $emoji is null.
     *
     * @param  string  $type  single | group
     * @return int|array<int, array{user_id: int, name: string, emoji: string}> A refusal code, or all emoji now on it.
     */
    public function set(User $user, string $type, int $messageId, ?string $emoji): int|array
    {
        $message = $type === 'single' ? Chat::find($messageId) : GroupMessage::find($messageId);
        $refusal = $message === null ? self::NOT_FOUND : $this->refusal($user, $message);
        if ($refusal !== null) {
            return $refusal;
        }

        $key = ['message_type' => $type, 'message_id' => $messageId, 'user_id' => $user->id];
        if ($emoji === null) {
            MessageEmoji::where($key)->delete();
        } else {
            MessageEmoji::updateOrCreate($key, ['emoji' => $emoji]);
        }

        $emojis = $this->emojisOn($type, $messageId);
        $chatId = $message instanceof Chat ? $message->room_id : $message->group_id;
        try {
            broadcast(new MessageEmojiEvent($type, (int) $chatId, $messageId, $emojis));
        } catch (\Throwable $e) {
            Log::error('MessageEmojiEvent broadcast failed', ['message_id' => $messageId, 'error' => $e->getMessage()]);
        }
        if ($emoji !== null && $message->sender_id !== $user->id) {
            $this->tellAuthor($user, $message, $emoji);
        }

        return $emojis;
    }

    /**
     * All emoji on one message, oldest first.
     *
     * @return array<int, array{user_id: int, name: string, emoji: string}>
     */
    public function emojisOn(string $type, int $messageId): array
    {
        return MessageEmoji::present(
            MessageEmoji::with('user:id,first_name,last_name')
                ->where('message_type', $type)
                ->where('message_id', $messageId)
                ->orderBy('id')
                ->get()
        );
    }

    /**
     * The chats-list line of every chat where an emoji is the newest thing,
     * as WhatsApp shows it: 'Maya reacted 😂 to "see you"'. One query for the
     * whole list.
     *
     * @param  string  $type  single | group
     * @param  array<int, \DateTimeInterface|null>  $afterByChat  When each chat's last message was sent, by room id (single) or group id (group).
     * @return array<int, string> The line by chat id; a chat without one is absent.
     */
    public function previews(string $type, array $afterByChat, int $viewerId): array
    {
        if ($afterByChat === []) {
            return [];
        }
        [$table, $column] = $type === 'single' ? ['chats', 'room_id'] : ['group_messages', 'group_id'];
        // ponytail: one OR branch per chat; chunk the chats if a user ever has
        // close to a thousand (SQLite's expression depth limit).
        // ponytail: loads every emoji row newer than each chat's last message
        // and keeps the first per chat (the old query took one row). Cap the
        // rows per chat or chunk the chats if a busy chat list feels slow.
        $rows = MessageEmoji::query()
            ->join($table, $table.'.id', '=', 'message_emojis.message_id')
            ->where('message_emojis.message_type', $type)
            ->whereNull($table.'.deleted_at')
            ->where(function ($chats) use ($afterByChat, $table, $column) {
                foreach ($afterByChat as $chatId => $after) {
                    $chats->orWhere(fn ($chat) => $chat
                        ->where($table.'.'.$column, $chatId)
                        ->when($after, fn ($q) => $q->where('message_emojis.updated_at', '>', $after)));
                }
            })
            ->orderByDesc('message_emojis.updated_at')
            ->select('message_emojis.*', $table.'.text as message_text', $table.'.file as message_file', $table.'.message_type as kind', $table.'.'.$column.' as chat_id')
            ->with('user:id,first_name')
            ->get();

        $lines = [];
        foreach ($rows as $row) {
            // Newest first, so the first row of a chat is its line.
            $lines[$row->getAttribute('chat_id')] ??= $this->previewLine($row, $viewerId);
        }

        return $lines;
    }

    /** One chats-list line from an emoji row of [previews]. */
    private function previewLine(MessageEmoji $row, int $viewerId): string
    {
        $who = $row->user_id === $viewerId ? 'You' : ($row->user->first_name ?? 'Someone');
        $text = trim((string) $row->getAttribute('message_text'));
        $what = match (true) {
            $row->getAttribute('kind') === 'reaction' => 'a reaction',
            $text !== '' => '"'.Str::limit($text, 30).'"',
            (bool) preg_match('/\.(mp4|mov|m4v|webm|3gp)$/i', (string) $row->getAttribute('message_file')) => 'a video',
            (bool) $row->getAttribute('message_file') => 'a photo',
            default => 'a message',
        };

        return $who.' reacted '.$row->emoji.' to '.$what;
    }

    /** Why $user may not put an emoji on $message, or null when they may. */
    private function refusal(User $user, Chat|GroupMessage $message): ?int
    {
        if ($message instanceof Chat) {
            if (! in_array($user->id, [$message->sender_id, $message->receiver_id], true)) {
                return self::NOT_FOUND;
            }
            $other = $message->sender_id === $user->id ? $message->receiver_id : $message->sender_id;
            if (! $this->friends->canMessage($user->id, (int) $other)) {
                return self::NOT_FRIENDS;
            }
        } elseif (! Group::find($message->group_id)?->isMember($user->id)) {
            return self::NOT_FOUND;
        }

        return $message->one_time ? self::ONE_TIME : null;
    }

    /** "Maya reacted 😂 to your photo", to the message's author only. */
    private function tellAuthor(User $from, Chat|GroupMessage $message, string $emoji): void
    {
        $author = User::find($message->sender_id);
        if ($author === null) {
            return;
        }
        $body = $from->first_name.' reacted '.$emoji.' to '.$this->what($message);
        if ($message instanceof Chat) {
            $this->notifier->emojiInChat($from, $author, $body, (int) $message->room_id, $message->id);
        } elseif ($group = Group::find($message->group_id)) {
            $this->notifier->emojiInGroup($author, $group, $body, $message->id);
        }
    }

    /** "your reaction", "your video", "your photo" or "your message". */
    private function what(Chat|GroupMessage $message): string
    {
        if ($message->message_type === 'reaction') {
            return 'your reaction';
        }
        if (! $message->file) {
            return 'your message';
        }
        $isVideo = preg_match('/\.(mp4|mov|m4v|webm|3gp)$/i', (string) $message->file) === 1;

        return $isVideo ? 'your video' : 'your photo';
    }
}
