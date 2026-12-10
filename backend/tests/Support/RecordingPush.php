<?php

namespace Tests\Support;

use App\Models\User;
use App\Services\PushNotificationService;

/**
 * Stands in for the device push fan-out and keeps what would have been sent,
 * so tests can check who was notified and with what words.
 */
class RecordingPush extends PushNotificationService
{
    /** @var array<int, array{user: int, data: array<string, mixed>, badge: int|null}> */
    public array $sent = [];

    public function sendToUser(User $user, array $notifyData, ?int $badge = null): void
    {
        $this->sent[] = ['user' => $user->id, 'data' => $notifyData, 'badge' => $badge];
    }

    /** @return array<int, array<string, mixed>> What $user was sent. */
    public function to(User $user): array
    {
        return array_values(array_map(
            fn ($s) => $s['data'],
            array_filter($this->sent, fn ($s) => $s['user'] === $user->id),
        ));
    }
}
