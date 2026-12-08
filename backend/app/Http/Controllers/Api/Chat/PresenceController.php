<?php

namespace App\Http\Controllers\Api\Chat;

use App\Http\Controllers\Controller;
use App\Models\Group;
use App\Models\User;
use App\Services\PresenceService;
use App\Traits\ApiResponse;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Online, last seen and typing (see {@see PresenceService} for the rules).
 */
class PresenceController extends Controller
{
    use ApiResponse;

    public function __construct(private readonly PresenceService $presence)
    {
        parent::__construct();
    }

    /**
     * POST /presence {online: bool}: the app opened, is still open, or left.
     */
    public function report(Request $request): JsonResponse
    {
        $data = $request->validate(['online' => ['required', 'boolean']]);
        $this->presence->report($request->user('api'), (bool) $data['online']);

        return $this->success([], 'OK');
    }

    /**
     * GET /presence/{user}: what the caller may see of a friend's online and
     * last seen.
     */
    public function show(Request $request, User $user): JsonResponse
    {
        return $this->success($this->presence->presenceFor($request->user('api'), $user), 'OK');
    }

    /**
     * PUT /presence-privacy {last_seen: friends|nobody, online: friends|same}.
     */
    public function updatePrivacy(Request $request): JsonResponse
    {
        $data = $request->validate([
            'last_seen' => ['required', 'in:friends,nobody'],
            'online' => ['required', 'in:friends,same'],
        ]);
        $this->presence->updatePrivacy($request->user('api'), $data['last_seen'], $data['online']);

        return $this->success($data, 'Privacy updated.');
    }

    /** POST /auth/chat/typing/{user}: typing to a friend. */
    public function typing(Request $request, User $user): JsonResponse
    {
        $this->presence->typingTo($request->user('api'), $user->id);

        return $this->success([], 'OK');
    }

    /** POST /auth/group/{group}/typing: typing in a group you belong to. */
    public function groupTyping(Request $request, Group $group): JsonResponse
    {
        $sender = $request->user('api');
        if (! $group->isMember($sender->id)) {
            return $this->error([], 'You are not a member of this group.', 403);
        }
        $this->presence->typingInGroup($sender, $group);

        return $this->success([], 'OK');
    }
}
