<?php

namespace App\Services;

use App\Exceptions\ApiException;
use App\Http\Controllers\Api\FirebaseTokenController;
use App\Models\FirebaseTokens;
use App\Models\User;

/**
 * Business logic for per-device Firebase Cloud Messaging (FCM) tokens.
 *
 * Extracted from {@see FirebaseTokenController} so
 * the controller only validates input and shapes responses. That controller
 * uses bespoke `response()->json` envelopes rather than the ApiResponse
 * trait, so these methods simply return data (or null) — they do not throw
 * {@see ApiException}; validation and not-found branches
 * stay as direct responses in the controller.
 */
class FirebaseTokenService
{
    /**
     * Register (or refresh) the FCM token for the user's device.
     *
     * Any existing token for the same user + device is removed first so
     * each device keeps exactly one current token.
     *
     * Note: the pre-refactor `if ($firebase)` test is on a query builder
     * object, which is always truthy — the guard is effectively a no-op
     * and is preserved verbatim here.
     *
     * @param  User  $user  The authenticated user.
     * @param  string  $token  The FCM token to store.
     * @param  string  $deviceId  The device the token belongs to.
     * @return FirebaseTokens The newly saved token row.
     *
     * @throws \Exception On an unexpected save failure; the controller
     *                    maps it to its bespoke 418 envelope.
     */
    public function store(User $user, $token, $deviceId): FirebaseTokens
    {
        // First delete any existing token for this device so the device
        // never accumulates more than one current token.
        $firebase = FirebaseTokens::where('user_id', $user->id)->where('device_id', $deviceId);
        if ($firebase) {
            $firebase->delete();
        }
        // One phone belongs to one account: a phone that switched accounts
        // without signing out must stop getting the old account's pushes.
        FirebaseTokens::where('token', $token)->delete();

        $data = new FirebaseTokens;
        $data->user_id = $user->id;
        $data->token = $token;
        $data->device_id = $deviceId;
        $data->status = 'active';
        $data->save();

        return $data;
    }

    /**
     * Fetch the user's FCM token for a specific device.
     *
     * @param  User  $user  The authenticated user.
     * @param  string  $deviceId  The device whose token to fetch.
     * @return FirebaseTokens|null The token row, or null when none exists.
     */
    public function getToken(User $user, $deviceId): ?FirebaseTokens
    {
        return FirebaseTokens::where('user_id', $user->id)
            ->where('device_id', $deviceId)
            ->first();
    }

    /**
     * Forget tokens not registered again for $days days.
     *
     * The app re-registers its token every time it opens signed in, so a
     * token this old belongs to a phone that stopped using Reacti. Firebase
     * advises pruning stale tokens; iOS tokens never expire on their own.
     *
     * @param  int  $days  Age after which a token counts as stale.
     * @return int How many tokens were deleted.
     */
    public static function pruneStale(int $days = 60): int
    {
        return FirebaseTokens::where('updated_at', '<', now()->subDays($days))->delete();
    }

    /**
     * Remove the user's FCM token for a specific device.
     *
     * Note: the pre-refactor `if ($user)` test is on a query builder
     * object, which is always truthy — so the `else`/404 branch in the
     * controller is effectively dead. This is preserved verbatim: the
     * delete always runs and `true` is always returned.
     *
     * @param  User  $user  The authenticated user.
     * @param  string  $deviceId  The device whose token to remove.
     * @return bool Always true (the always-true guard is preserved).
     */
    public function deleteToken(User $user, $deviceId): bool
    {
        $tokens = FirebaseTokens::where('user_id', $user->id)->where('device_id', $deviceId);
        if ($tokens) {
            $tokens->delete();

            return true;
        }

        return false;
    }
}
