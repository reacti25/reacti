<?php

use App\Http\Controllers\Api\AppVersionController;
use App\Http\Controllers\Api\Auth\AnalyticsOptOutController;
use App\Http\Controllers\Api\Auth\AuthenticationController;
use App\Http\Controllers\Api\Auth\ResetPasswordController;
use App\Http\Controllers\Api\Auth\UserProfileController;
use App\Http\Controllers\Api\Chat\ChatController;
use App\Http\Controllers\Api\Chat\ChatSettingsController;
use App\Http\Controllers\Api\Chat\EmojiController;
use App\Http\Controllers\Api\Chat\ForwardMessageController;
use App\Http\Controllers\Api\Chat\Group\GroupCreateController;
use App\Http\Controllers\Api\Chat\Group\GroupManageMemberController;
use App\Http\Controllers\Api\Chat\Group\GroupMessageController;
use App\Http\Controllers\Api\Chat\Group\GroupOneTimeController;
use App\Http\Controllers\Api\Chat\PresenceController;
use App\Http\Controllers\Api\FirebaseTokenController;
use App\Http\Controllers\Api\Friend\FindFriendController;
use App\Http\Controllers\Api\Friend\FriendRequestController;
use App\Http\Controllers\Api\Friend\FriendsController;
use App\Http\Controllers\Api\Friend\ReportUserController;
use App\Http\Controllers\Api\InsightsController;
use App\Http\Controllers\Api\Invite\InviteController;
use App\Http\Controllers\Api\PrivacyController;
use App\Http\Controllers\Api\User\UserBlockController;
use App\Http\Controllers\Api\User\UserController;
use Illuminate\Support\Facades\Route;

// health-check
Route::get('/check', function () {
    return 'Project is running!';
});

// Guest user routes.
//
// Every route here is rate-limited. Without it the 4-digit OTP
// (10,000 combinations) is brute-forceable in minutes. `throttle:6,1`
// = 6 requests/minute/IP for the OTP- and password-sensitive routes;
// login/register get a more generous 12/minute so a user
// fat-fingering a password is not locked out, while still capping
// automated attacks.
Route::group(['middleware' => 'guest:api'], function () {
    Route::post('/login', [AuthenticationController::class, 'login'])
        ->middleware('throttle:12,1');
    Route::post('/social-login', [AuthenticationController::class, 'socialLogin'])
        ->middleware('throttle:12,1');
    Route::post('/register', [AuthenticationController::class, 'register'])
        ->middleware('throttle:12,1');
    Route::post('/resend-register-otp', [AuthenticationController::class, 'resendRegisterOtp'])
        ->middleware('throttle:6,1');
    Route::post('/email-verify', [AuthenticationController::class, 'verifyEmail'])
        ->middleware('throttle:6,1');

    // Password Reset
    Route::post('/forgot-password', [ResetPasswordController::class, 'forgotPassword'])
        ->middleware('throttle:6,1');
    Route::post('/verify-otp', [ResetPasswordController::class, 'verifyOTP'])
        ->middleware('throttle:6,1');
    Route::post('/resend-otp', [ResetPasswordController::class, 'resendOtp'])
        ->middleware('throttle:6,1');
    Route::post('/reset-password', [ResetPasswordController::class, 'ResetPassword'])
        ->middleware('throttle:6,1');
});

// Public: the newest app version per platform, so an older app offers to
// update when it opens (a phone not logged in may ask too).
Route::get('/app-version', [AppVersionController::class, 'show'])->middleware('throttle:60,1');

// Public: resolve an invite code to the inviter's public profile (a fresh
// install has no token yet). Throttled to blunt code enumeration.
Route::get('/invites/{code}', [InviteController::class, 'show'])
    ->where('code', '[A-Za-z0-9]+')
    ->middleware('throttle:30,1');

// One-time media file. No login: the app's image and video widgets load plain
// URLs, so the link itself carries a signature (see OneTimeMediaService) and
// stops working once the media's open window has closed. No file extension in
// the path: the live web server would answer that as a static file.
Route::get('/one-time-media/{message_id}/{signature}', [ChatController::class, 'oneTimeMedia'])
    ->whereNumber('message_id')
    ->name('chat.one-time-media');

// The group version: one link per member, so each member's once is their own
// (see GroupOneTimeMediaService).
Route::get('/group-one-time-media/{message_id}/{user_id}/{signature}', [GroupOneTimeController::class, 'media'])
    ->whereNumber(['message_id', 'user_id'])
    ->name('group.one-time-media');

// Insights dashboard build only: shared-secret token, not a user login.
Route::get('/internal/insights', [InsightsController::class, 'index'])
    ->middleware('throttle:30,1');

Route::group(['middleware' => 'auth:api'], function () {

    Route::post('/logout', [AuthenticationController::class, 'logout']); // working

    // Persist the analytics opt-out preference (honoured server-side).
    Route::post('/analytics-opt-out', [AnalyticsOptOutController::class, 'store']);

    // Profile
    Route::get('/profile', [UserProfileController::class, 'profile']); // working
    Route::post('/update-profile', [UserProfileController::class, 'updateProfile']); // working
    Route::post('/update-username', [UserProfileController::class, 'updateUsername']); // working
    // Asked on every pause in typing, so its own generous limit.
    Route::get('/username-available', [UserProfileController::class, 'usernameAvailable'])->middleware('throttle:60,1');
    Route::post('/update-password', [UserProfileController::class, 'updatePassword']); // working
    Route::put('/read-receipts', [UserProfileController::class, 'updateReadReceipts']);

    // Online, last seen and typing (WhatsApp rules, friends only).
    Route::post('/presence', [PresenceController::class, 'report']);
    Route::get('/presence/{user}', [PresenceController::class, 'show']);
    Route::put('/presence-privacy', [PresenceController::class, 'updatePrivacy']);
    Route::post('/auth/chat/typing/{user}', [PresenceController::class, 'typing']);
    Route::post('/auth/group/{group}/typing', [PresenceController::class, 'groupTyping']);

    // Mute / mark as unread per chat, and the Notifications page.
    Route::put('/auth/chat/settings', [ChatSettingsController::class, 'update']);
    Route::put('/auth/message/emoji', [EmojiController::class, 'update']);
    Route::get('/notification-settings', [ChatSettingsController::class, 'showNotifications']);
    Route::put('/notification-settings', [ChatSettingsController::class, 'updateNotifications']);
    Route::delete('/delete-profile', [UserProfileController::class, 'deleteProfile']); // working

    // find contact
    Route::post('/find-contacts', [FindFriendController::class, 'findContacts']);

    // Personal invites (Feature 5). Minting is rate-limited so a code can't be
    // churned in bulk. Resolving is the public route below.
    Route::post('/invites', [InviteController::class, 'store'])->middleware('throttle:12,1');
    Route::post('/invites/{code}/connect', [InviteController::class, 'connect']);

    // user list
    // Throttled: discovery is the one authenticated surface a stranger can
    // walk, and without a cap it can be enumerated in a loop however narrow
    // each individual query is.
    Route::get('/user-list', [UserController::class, 'userList'])
        ->middleware('throttle:30,1');

    // Friend request system
    Route::prefix('/friends')->group(function () {
        Route::post('/send-request', [FriendRequestController::class, 'sendRequest']); // working: send friend request
        Route::post('/cancel-request', [FriendRequestController::class, 'cancelRequest']); // working: cancle friend request
        Route::post('/accept-request', [FriendRequestController::class, 'acceptRequest']); // working: accept friend request
        Route::post('/decline-request', [FriendRequestController::class, 'declineRequest']); // working: decline friend request
        Route::get('/requests', [FriendRequestController::class, 'getRequests']); // working: all incoming requests
        Route::get('/requests/sent/list', [FriendRequestController::class, 'getSentRequests']); // working all send friend request

        Route::get('/list', [FriendsController::class, 'friendList']); // all firend list all auth user

        Route::get('/users/{user}/', [FriendsController::class, 'userFriendList']); // Get another user's friend list

        Route::delete('/unfriend/{id}', [FriendsController::class, 'unfriend']);
    });

    // Another user's public profile (name, username, photo, bio)
    Route::get('/user-profile/{userId}', [UserController::class, 'publicProfile'])->whereNumber('userId');

    // User Report system
    Route::prefix('/report')->group(function () {
        Route::post('/user/{reported_user_id}', [ReportUserController::class, 'reportUser']); // working
        Route::get('/list', [ReportUserController::class, 'reportedUsers']); // working
    });

    // User Block system
    Route::prefix('/block')->group(function () {
        Route::post('/user/{block_user_id}', [UserBlockController::class, 'toggleBlock']); // working
        Route::get('/list', [UserBlockController::class, 'blockedUsers']); // working
    });

    Route::middleware(['auth:api'])->controller(ChatController::class)->prefix('auth/chat')->group(function () {
        Route::get('/list', 'listCombined'); // working
        Route::post('/send/{receiver_id}', 'send'); // working
        Route::get('/conversation/{receiver_id}', 'conversation'); // working
        Route::get('/seen/all/{receiver_id}', 'seenAll'); // working
        Route::delete('/delete/{receiver_id}', 'deleteChat'); // working
        Route::delete('/delete/chat/messages', 'deleteMessage'); // working
        Route::post('/edit/{message_id}', 'editMessage'); // edit own message within 10-min window
        Route::post('/delete-for-me', 'deleteForMe'); // hide a message for the caller only
        Route::post('/mark-viewed/{message_id}', 'markAsViewed'); // wroking
        // The original sender finished watching a one-time reaction: erase the exchange.
        Route::post('/one-time/{message_id}/finish', 'finishOneTime');
        // The viewer took a screenshot of a one-time message (iPhone): tell its sender.
        Route::post('/one-time/{message_id}/screenshot', 'oneTimeScreenshot');
    });

    // Forward one message to many recipients (1:1 chats and/or groups). Its own
    // controller (not ChatController) since it spans both chat and group sends.
    Route::middleware(['auth:api'])->post('/auth/chat/forward', [ForwardMessageController::class, 'forward']);

    // The "Chatting System Version 2.0" route group (v2/auth/chat/*,
    // SingleChatController) was removed — it was an unadopted parallel
    // implementation: the mobile client only ever called the v1
    // auth/chat/* routes above. See docs/refactor/big-refactor-plan.md.

    // New group chat routes
    Route::middleware(['auth:api'])->prefix('auth/group')->group(function () {

        // gorup opertation routes
        Route::post('/create', [GroupCreateController::class, 'createGroup']); // working
        Route::get('/list', [GroupCreateController::class, 'listGroups']); // done
        Route::get('/{group_id}', [GroupCreateController::class, 'groupDetails']); // done
        Route::post('/{group_id}/update', [GroupCreateController::class, 'updateGroup']); // absolutely working
        Route::post('/{group_id}/update/avatar', [GroupCreateController::class, 'updateAvatar']); // working

        // message routes
        Route::post('/{group_id}/send', [GroupMessageController::class, 'sendMessage']); // working
        Route::post('/{group_id}/message/{message_id}', [GroupMessageController::class, 'editMessage']); // working
        Route::get('/{group_id}/messages', [GroupMessageController::class, 'getMessages']); // working
        Route::post('/mark-viewed/{message_id}', [GroupMessageController::class, 'markAsViewed']); // wroking
        Route::get('/{group_id}/messages/media', [GroupMessageController::class, 'messageMedia']);
        Route::post('/{group_id}/read', [GroupMessageController::class, 'markAsRead']); // working
        Route::delete('/{group_id}/delete-messages', [GroupMessageController::class, 'deleteMessages']); // working
        Route::get('/message/{message_id}/info', [GroupMessageController::class, 'messageInfo']); // Read by / Delivered to
        Route::post('/message/{message_id}/delete-for-me', [GroupMessageController::class, 'deleteForMe']); // hide a group message for the caller only
        // One-time media: the caller watched it to the end / took a screenshot.
        Route::post('/one-time/{message_id}/finish', [GroupOneTimeController::class, 'finish']);
        Route::post('/one-time/{message_id}/screenshot', [GroupOneTimeController::class, 'screenshot']);

        // group member routes
        Route::post('/{group_id}/add-members', [GroupManageMemberController::class, 'addMembers']); // working
        Route::delete('/{group_id}/remove-member/{user_id}', [GroupManageMemberController::class, 'removeMember']); // working
        Route::post('/{group_id}/make-admin/{user_id}', [GroupManageMemberController::class, 'makeAdmin']); // working
        Route::post('/{group_id}/remove-admin/{user_id}', [GroupManageMemberController::class, 'removeAdmin']); // working
        Route::post('/{group_id}/leave', [GroupManageMemberController::class, 'leaveGroup']); // working
        Route::delete('/{group_id}/delete', [GroupManageMemberController::class, 'deleteGroup']); // working
    });

    // Privacy Policy and Terms & Conditions
    Route::get('/privacy-policy', [PrivacyController::class, 'index']); //

    Route::middleware(['auth:api'])->controller(FirebaseTokenController::class)->prefix('firebase')->group(function () {
        Route::post('token/add', 'store');
        Route::post('token/get', 'getToken');
        Route::post('token/delete', 'deleteToken');
    });
});
