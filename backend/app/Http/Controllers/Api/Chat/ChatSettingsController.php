<?php

namespace App\Http\Controllers\Api\Chat;

use App\Http\Controllers\Controller;
use App\Services\ChatSettingsService;
use App\Services\Notifier;
use App\Traits\ApiResponse;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Mute and "mark as unread" per chat, and the Notifications page switches.
 */
class ChatSettingsController extends Controller
{
    use ApiResponse;

    public function __construct(
        private readonly ChatSettingsService $chatSettings,
        private readonly Notifier $notifier,
    ) {
        parent::__construct();
    }

    /**
     * PUT /auth/chat/settings {type: single|group, id, mute?: 8h|1w|always|off, unread?: bool}
     */
    public function update(Request $request): JsonResponse
    {
        $data = $request->validate([
            'type' => ['required', 'in:single,group'],
            'id' => ['required', 'integer'],
            'mute' => ['nullable', 'in:'.implode(',', ChatSettingsService::MUTE_CHOICES)],
            'unread' => ['nullable', 'boolean'],
        ]);
        $row = $this->chatSettings->update(
            $request->user('api')->id,
            $data['type'],
            (int) $data['id'],
            $data['mute'] ?? null,
            isset($data['unread']) ? (bool) $data['unread'] : null,
        );

        return $this->success([
            'muted_until' => $row->muted_until?->toIso8601String(),
            'marked_unread' => (bool) $row->marked_unread,
        ], 'Saved.');
    }

    /** GET /notification-settings: the switches, defaults filled in. */
    public function showNotifications(Request $request): JsonResponse
    {
        return $this->success($this->notifier->prefs($request->user('api')), 'OK');
    }

    /** PUT /notification-settings: any of the switches; the rest stay. */
    public function updateNotifications(Request $request): JsonResponse
    {
        $rules = array_fill_keys(array_keys(Notifier::DEFAULT_PREFS), ['sometimes', 'boolean']);
        $data = array_map('boolval', $request->validate($rules));
        $user = $request->user('api');
        $user->update(['notification_prefs' => array_merge($this->notifier->prefs($user), $data)]);

        return $this->success($this->notifier->prefs($user->fresh()), 'Saved.');
    }
}
