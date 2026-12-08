<?php

namespace App\Services;

use App\Models\Group;
use App\Models\User;

/**
 * The one door every push goes through, applying the user's choices the way
 * WhatsApp does:
 *
 * - the Notifications page switches (messages, groups, reactions, friend
 *   requests) and "Show preview" (off: the text becomes "New message");
 * - a muted chat sends nothing, except a reply to your own message in a
 *   muted group, which still notifies you.
 */
class Notifier
{
    /** The Notifications page switches, all on by default. */
    public const DEFAULT_PREFS = [
        'messages' => true,
        'groups' => true,
        'reactions' => true,
        'friend_requests' => true,
        'preview' => true,
    ];

    public function __construct(
        private readonly PushNotificationService $push,
        private readonly ChatSettingsService $chatSettings,
        private readonly FriendService $friends,
    ) {}

    /**
     * $user's switches, with defaults for any not saved.
     *
     * @return array<string, bool>
     */
    public function prefs(User $user): array
    {
        return array_merge(self::DEFAULT_PREFS, (array) ($user->notification_prefs ?? []));
    }

    /**
     * Push $notifyData to $to unless their choices say not to.
     *
     * @param  string  $switch  The switch that governs it: messages | groups | reactions | friend_requests.
     * @param  array{title: string, body: string, icon?: string, data?: array<string, string>}  $notifyData
     * @param  string|null  $chatType  single | group, for the mute check (null: not a chat).
     * @param  bool  $repliesToThem  A reply to $to's own message (beats a group mute).
     * @param  int|null  $badge  The app icon number to set.
     */
    public function notify(
        User $to,
        string $switch,
        array $notifyData,
        ?string $chatType = null,
        ?int $chatId = null,
        bool $repliesToThem = false,
        ?int $badge = null,
    ): void {
        $prefs = $this->prefs($to);
        if (! ($prefs[$switch] ?? true)) {
            return;
        }
        if ($chatType !== null && $chatId !== null
            && $this->chatSettings->isMuted($to->id, $chatType, $chatId)
            && ! ($chatType === 'group' && $repliesToThem)) {
            return;
        }
        if (! $prefs['preview']) {
            $notifyData['body'] = 'New message';
        }
        $this->push->sendToUser($to, $notifyData, $badge);
    }

    /**
     * "Dana wants to be friends". Quiet (no push; the request still waits in
     * the app) when the two share no friend, so strangers cannot buzz anyone.
     * ponytail: invite and QR requests count as strangers until they exist.
     */
    public function friendRequest(User $from, User $to): void
    {
        if (! $this->friends->hasMutualFriend($from->id, $to->id)) {
            return;
        }
        $this->notify($to, 'friend_requests', $this->personal(
            $from,
            $from->first_name.' wants to be friends',
            ['type' => 'friend_request', 'id' => (string) $from->id],
        ));
    }

    /** "You and Dana are friends now. Send your first Reacti." */
    public function friendAccepted(User $accepter, User $requester): void
    {
        $this->notify($requester, 'friend_requests', $this->personal(
            $accepter,
            'You and '.$accepter->first_name.' are friends now. Send your first Reacti.',
            // No chat room exists yet, so the tap opens the Friends tab.
            ['type' => 'friend_accepted', 'id' => (string) $accepter->id],
        ));
    }

    /**
     * "Dana added you to Weekend", to each newly added member.
     *
     * @param  array<int, int>  $memberIds
     */
    public function addedToGroup(User $admin, Group $group, array $memberIds): void
    {
        foreach (User::whereIn('id', $memberIds)->get() as $member) {
            $this->notify($member, 'groups', [
                'title' => (string) $group->name,
                'body' => $admin->first_name.' added you to '.$group->name,
                'icon' => $group->avatar ?? config('settings.logo'),
                'data' => [
                    'type' => 'chat_group',
                    'roomId' => (string) $group->id,
                    'name' => (string) $group->name,
                    'groupImage' => (string) ($group->avatar ?? ''),
                ],
            ], 'group', $group->id);
        }
    }

    /** An emoji on $author's 1:1 message; the tap opens the chat at it. */
    public function emojiInChat(User $from, User $author, string $body, int $roomId, int $messageId): void
    {
        $this->notify($author, 'reactions', $this->personal($from, $body, [
            'type' => 'chat_1to1',
            'id' => (string) $from->id,
            'roomId' => (string) $roomId,
            'name' => $this->fullName($from),
            'image' => (string) ($from->avatar ?? ''),
            'messageId' => (string) $messageId,
        ]), 'single', $from->id);
    }

    /** An emoji on $author's group message, under the group's name. */
    public function emojiInGroup(User $author, Group $group, string $body, int $messageId): void
    {
        $this->notify($author, 'reactions', [
            'title' => (string) $group->name,
            'body' => $body,
            'icon' => $group->avatar ?? config('settings.logo'),
            'data' => [
                'type' => 'chat_group',
                'roomId' => (string) $group->id,
                'name' => (string) $group->name,
                'groupImage' => (string) ($group->avatar ?? ''),
                'messageId' => (string) $messageId,
            ],
        ], 'group', $group->id);
    }

    /**
     * "Dana joined from your invite" to the inviter; someone who already had
     * an account gets the accepted-request words instead.
     */
    public function joinedFromInvite(User $inviter, User $invitee): void
    {
        $joinedNow = $invitee->created_at !== null && $invitee->created_at->gt(now()->subDay());
        if (! $joinedNow) {
            $this->friendAccepted($invitee, $inviter);

            return;
        }
        $this->notify($inviter, 'friend_requests', $this->personal(
            $invitee,
            $invitee->first_name.' joined from your invite',
            ['type' => 'friend_accepted', 'id' => (string) $invitee->id],
        ));
    }

    /** An emoji on $author's 1:1 message; the tap opens the chat at it. */
    public function emojiInChat(User $from, User $author, string $body, int $roomId, int $messageId): void
    {
        $this->notify($author, 'reactions', $this->personal($from, $body, [
            'type' => 'chat_1to1',
            'id' => (string) $from->id,
            'roomId' => (string) $roomId,
            'name' => $this->fullName($from),
            'image' => (string) ($from->avatar ?? ''),
            'messageId' => (string) $messageId,
        ]), 'single', $from->id);
    }

    /** An emoji on $author's group message, under the group's name. */
    public function emojiInGroup(User $author, Group $group, string $body, int $messageId): void
    {
        $this->notify($author, 'reactions', [
            'title' => (string) $group->name,
            'body' => $body,
            'icon' => $group->avatar ?? config('settings.logo'),
            'data' => [
                'type' => 'chat_group',
                'roomId' => (string) $group->id,
                'name' => (string) $group->name,
                'groupImage' => (string) ($group->avatar ?? ''),
                'messageId' => (string) $messageId,
            ],
        ], 'group', $group->id);
    }

    /**
     * A push from $from: their name as the title, their photo as the icon.
     *
     * @param  array<string, string>  $data
     * @return array{title: string, body: string, icon: string, data: array<string, string>}
     */
    private function personal(User $from, string $body, array $data): array
    {
        return [
            'title' => $this->fullName($from),
            'body' => $body,
            'icon' => $from->avatar ?? config('settings.logo'),
            'data' => $data,
        ];
    }

    private function fullName(User $u): string
    {
        return trim($u->first_name.' '.$u->last_name);
    }
}
