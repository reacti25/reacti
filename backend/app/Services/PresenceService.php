<?php

namespace App\Services;

use App\Events\TypingEvent;
use App\Models\Group;
use App\Models\User;
use Illuminate\Support\Facades\Log;

/**
 * "online", "last seen" and "typing…", following WhatsApp's rules.
 *
 * - The app reports online when it opens and every minute while open, and
 *   offline when it goes to the background. Online lasts {@see ONLINE_SECONDS}
 *   past the last report, so a killed app drops off by itself.
 * - An open chat asks again every 30s; typing and new messages show
 *   "online" at once. ponytail: polled, not pushed; add a presence channel
 *   if 30s ever feels slow.
 * - Only friends ever see any of it (Reacti is friends-only).
 * - Last seen: friends or nobody, and reciprocal: hide yours and you stop
 *   seeing others'. Online: friends, or the same as last seen.
 * - Typing has no setting, as in WhatsApp.
 */
class PresenceService
{
    /** How long one "I'm online" report lasts; the app reports every 60s. */
    public const ONLINE_SECONDS = 90;

    public function __construct(private readonly FriendService $friends) {}

    /**
     * Record that $user's app is open (or not). Last seen is the request's
     * own activity stamp (the base controller sets it), so leaving sets it.
     *
     * @param  User  $user  The reporting user.
     * @param  bool  $online  True on open and on each heartbeat; false on leaving.
     */
    public function report(User $user, bool $online): void
    {
        $user->update(['online_until' => $online ? now()->addSeconds(self::ONLINE_SECONDS) : null]);
    }

    /**
     * What $viewer may see of $target's presence.
     *
     * @return array{online: bool, last_seen_at: string|null}
     */
    public function presenceFor(User $viewer, User $target): array
    {
        if (! $this->friends->canMessage($viewer->id, $target->id)) {
            return ['online' => false, 'last_seen_at' => null];
        }
        $lastSeenVisible = $target->last_seen_privacy !== 'nobody'
            && $viewer->last_seen_privacy !== 'nobody';

        return [
            'online' => $this->onlineVisible($target) && $this->isOnline($target),
            'last_seen_at' => $lastSeenVisible ? $target->last_activity_at?->toIso8601String() : null,
        ];
    }

    /**
     * Save $user's two choices.
     *
     * @param  string  $lastSeen  friends | nobody
     * @param  string  $online  friends | same
     */
    public function updatePrivacy(User $user, string $lastSeen, string $online): void
    {
        $user->update(['last_seen_privacy' => $lastSeen, 'online_privacy' => $online]);
    }

    /**
     * Tell the 1:1 friend that $sender is typing. Does nothing for a
     * non-friend, as the send it precedes would be refused.
     */
    public function typingTo(User $sender, int $receiverId): void
    {
        if ($this->friends->canMessage($sender->id, $receiverId)) {
            $this->broadcastTyping([$receiverId], $sender, null);
        }
    }

    /** Tell the other members of $group that $sender is typing. */
    public function typingInGroup(User $sender, Group $group): void
    {
        $others = $group->members()->where('user_id', '!=', $sender->id)->pluck('user_id')->all();
        $this->broadcastTyping($others, $sender, $group->id);
    }

    /**
     * @param  array<int, int|string>  $receiverIds
     */
    private function broadcastTyping(array $receiverIds, User $sender, ?int $groupId): void
    {
        foreach ($receiverIds as $id) {
            try {
                broadcast(new TypingEvent((int) $id, $sender->id, (string) $sender->first_name, $groupId));
            } catch (\Throwable $e) {
                Log::error('TypingEvent broadcast failed', ['receiver_id' => $id, 'error' => $e->getMessage()]);
            }
        }
    }

    /** Whether $user's app reported in within the last {@see ONLINE_SECONDS}. */
    private function isOnline(User $user): bool
    {
        return $user->online_until !== null && $user->online_until->isFuture();
    }

    /**
     * Whether $user lets friends see when they are online. Compared against
     * the hiding values, so a model not refreshed from the DB (column
     * default not loaded) counts as the default.
     */
    private function onlineVisible(User $user): bool
    {
        return $user->online_privacy !== 'same' || $user->last_seen_privacy !== 'nobody';
    }
}
