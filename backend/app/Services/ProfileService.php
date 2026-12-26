<?php

namespace App\Services;

use App\Exceptions\ApiException;
use App\Helpers\Helper;
use App\Http\Controllers\Api\Auth\UserProfileController;
use App\Http\Middleware\RejectTokensFromBeforePasswordChange;
use App\Models\Chat;
use App\Models\FirebaseTokens;
use App\Models\Group;
use App\Models\GroupMessage;
use App\Models\User;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;

/**
 * Business logic for the authenticated user's own account.
 *
 * Extracted from {@see UserProfileController}.
 * Every method operates on the caller's own `User` model — there is no
 * way to act on another user here.
 */
class ProfileService
{
    /**
     * @param  AppleLinkService  $appleLinks  Cancels the Apple link of a deleted account.
     */
    public function __construct(private AppleLinkService $appleLinks) {}

    /**
     * Reload the user with friend/group counts for the profile screen.
     *
     * Uses `withCount` so the totals come back in a single query, and
     * exposes a combined `total_friends` (requests sent + received).
     *
     * @param  User  $user  The authenticated user.
     * @return User The reloaded user with `*_count` and `total_friends`.
     */
    public function getProfile(User $user): User
    {
        $user = User::withCount([
            'friends as friends_count',
            'friendOf as friend_of_count',
            'groups as groups_count',
        ])->find($user->id);

        $user->total_friends = ($user->friends_count ?? 0) + ($user->friend_of_count ?? 0);

        return $user;
    }

    /**
     * Update the user's profile fields and, optionally, the avatar.
     *
     * When a new avatar is uploaded the previous file is removed first to
     * avoid orphaned images.
     *
     * @param  User  $user  The authenticated user.
     * @param  array  $data  Validated profile fields.
     * @param  UploadedFile|null  $avatar  New avatar image, if supplied.
     * @return User The updated user.
     */
    public function updateProfile(User $user, array $data, ?UploadedFile $avatar): User
    {
        if ($avatar) {
            if ($user->avatar) {
                Helper::deleteImage($user->avatar);
            }
            $data['avatar'] = Helper::uploadImage($avatar, 'profile');
        }

        $user->update($data);

        return $user;
    }

    /**
     * Set the user's reciprocal read-receipts preference.
     *
     * @param  User  $user  The authenticated user.
     * @param  bool  $enabled  Whether read receipts are on.
     * @return bool The persisted value.
     */
    public function updateReadReceipts(User $user, bool $enabled): bool
    {
        $user->update(['read_receipts' => $enabled]);

        return $user->read_receipts;
    }

    /**
     * Change the user's password after verifying the current one.
     *
     * Social-login accounts that never set a password are rejected. Every
     * other device is signed out; this one keeps its token.
     *
     * @param  User  $user  The authenticated user.
     * @param  string  $currentPassword  The user's current password.
     * @param  string  $newPassword  The new plaintext password.
     *
     * @throws ApiException 400 (social-login account with no password) or
     *                      422 (current password incorrect).
     */
    public function updatePassword(User $user, string $currentPassword, string $newPassword): void
    {
        if (! $user->password) {
            throw new ApiException('You are using social login. Please set up a password first.', 400);
        }

        if (! Hash::check($currentPassword, $user->password)) {
            throw new ApiException('Current password is incorrect.', 422);
        }

        $user->update(['password' => Hash::make($newPassword), 'password_changed_at' => now()]);
        RejectTokensFromBeforePasswordChange::keep();
    }

    /**
     * Delete the user's account and remove every media file it leaves behind.
     *
     * Also cancels "Sign in with Apple", which Apple requires.
     *
     * The current JWT is invalidated so the now-deleted user is logged
     * out immediately. The `User` model does not use soft deletes, so the
     * row is removed outright.
     *
     * @param  User  $user  The authenticated user.
     */
    public function deleteProfile(User $user): void
    {
        // Collected before the delete: the database cascade removes the rows
        // that point at these files, after which nothing could find them.
        $media = $this->accountMediaPaths($user);

        if ($user->avatar) {
            Helper::deleteImage($user->avatar);
        }

        if ($user->cover) {
            Helper::deleteImage($user->cover);
        }

        // firebase_tokens.user_id is restrictOnDelete: with a push token left
        // behind (every user who ever allowed notifications) the database
        // refused the delete and "Delete Account" failed. Tokens go first, in
        // the same transaction, so the account and its tokens go together.
        DB::transaction(function () use ($user) {
            FirebaseTokens::where('user_id', $user->id)->delete();
            $user->delete();
        });

        Helper::deleteFiles($media);
        // After the delete, so a delete that failed keeps its Apple login.
        $this->appleLinks->cancel($user);

        auth('api')->logout();
    }

    /**
     * Every stored media file that deleting this account makes unreachable.
     *
     * Deleting a user cascades in the database to: every 1:1 message they
     * sent or received, every group message they sent, and every group they
     * created along with all of that group's messages. Soft-deleted rows are
     * included because their files are still on disk.
     *
     * @param  User  $user  The account about to be deleted.
     * @return array<int, string|null> Stored paths (Helper::deleteFiles skips nulls).
     */
    private function accountMediaPaths(User $user): array
    {
        $paths = [];

        $chats = Chat::withTrashed()
            ->where(fn ($q) => $q->where('sender_id', $user->id)->orWhere('receiver_id', $user->id))
            // Whole rows: production's chats table has no thumbnail column,
            // and naming it in a select fails on MySQL.
            ->get();
        foreach ($chats as $chat) {
            $paths[] = $chat->file;
            $paths[] = $chat->thumbnail;
        }

        $groupMessages = GroupMessage::withTrashed()->where('sender_id', $user->id)->pluck('file');
        $ownGroups = Group::withTrashed()->where('created_by', $user->id)->get();
        foreach ($ownGroups as $group) {
            $groupMessages = $groupMessages->merge($group->mediaPaths());
        }

        return array_merge($paths, $groupMessages->all());
    }
}
