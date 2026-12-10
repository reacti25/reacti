<?php

namespace App\Services;

use App\Helpers\Helper;
use App\Http\Controllers\Api\Chat\Group\GroupManageMemberController;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\User;

/**
 * Business logic for group membership and roles.
 *
 * Extracted from {@see GroupManageMemberController}
 * so the controller only validates input, applies the soft-failure guard
 * clauses (group missing, not an admin, creator protections), and shapes
 * the JSON response. All DB writes are reproduced verbatim from the
 * pre-refactor controller — no behaviour change.
 */
class GroupMemberService
{
    /**
     * @param  FriendService  $friends  The friends-only rule for new members.
     */
    public function __construct(
        private readonly FriendService $friends,
        private readonly Notifier $notifier,
    ) {}

    /**
     * Add one or more members to a group.
     *
     * Only the admin's friends (no block either way) can be added; anyone
     * else, and users already in the group, are silently skipped. Only the
     * newly added user ids are returned. The caller is responsible for
     * confirming the group exists and that the auth user is an admin
     * before invoking this method.
     *
     * @param  Group  $group  The target group.
     * @param  int  $adminId  The admin doing the adding.
     * @param  array  $memberIds  User ids to add as `member`.
     * @return array The ids of the members that were actually added.
     */
    public function addMembers(Group $group, int $adminId, array $memberIds): array
    {
        $addedMembers = [];
        foreach ($this->friends->messageableIds($adminId, $memberIds) as $memberId) {
            if (! $group->isMember($memberId)) {
                GroupMember::create([
                    'group_id' => $group->id,
                    'user_id' => $memberId,
                    'role' => 'member',
                ]);
                $addedMembers[] = $memberId;
            }
        }

        $admin = User::find($adminId);
        if ($admin && $addedMembers !== []) {
            $this->notifier->addedToGroup($admin, $group, $addedMembers);
        }

        return $addedMembers;
    }

    /**
     * Remove a member from a group.
     *
     * The caller is responsible for confirming the group exists, that the
     * auth user is an admin, and that the target is not the group creator
     * before invoking this method.
     *
     * @param  int  $group_id  The target group.
     * @param  int  $user_id  The member to remove.
     */
    public function removeMember($group_id, $user_id): void
    {
        GroupMember::where('group_id', $group_id)->where('user_id', $user_id)->delete();
    }

    /**
     * Promote an existing member to admin.
     *
     * The caller is responsible for confirming the group exists and that
     * the auth user is an admin before invoking this method.
     *
     * @param  GroupMember  $member  The membership row to promote.
     */
    public function makeAdmin(GroupMember $member): void
    {
        $member->update(['role' => 'admin']);
    }

    /**
     * Demote a group admin back to a regular member.
     *
     * The caller is responsible for confirming the group exists, that the
     * auth user is an admin, that the target is not the owner, and that
     * the target currently holds the `admin` role before invoking this
     * method.
     *
     * @param  GroupMember  $member  The membership row to demote.
     */
    public function removeAdmin(GroupMember $member): void
    {
        $member->update(['role' => 'member']);
    }

    /**
     * Remove the authenticated user from a group.
     *
     * The caller is responsible for confirming the group exists and that
     * the auth user is not the group creator before invoking this method.
     *
     * @param  int  $group_id  The group to leave.
     * @param  int  $user_id  The authenticated user's id.
     */
    public function leaveGroup($group_id, $user_id): void
    {
        GroupMember::where('group_id', $group_id)->where('user_id', $user_id)->delete();
    }

    /**
     * Delete a group entirely.
     *
     * The caller is responsible for confirming the group exists and that
     * the auth user is the group creator before invoking this method.
     *
     * @param  Group  $group  The group to delete.
     */
    public function deleteGroup(Group $group): void
    {
        // Collected before the delete; removed only once the group is gone.
        $media = $group->mediaPaths();

        $group->delete();

        // The group's messages and avatar are unreachable now, so their
        // files leave the server too.
        Helper::deleteFiles($media);
    }
}
