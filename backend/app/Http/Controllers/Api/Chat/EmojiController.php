<?php

namespace App\Http\Controllers\Api\Chat;

use App\Http\Controllers\Controller;
use App\Services\EmojiService;
use App\Traits\ApiResponse;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * PUT /auth/message/emoji: put, change or take off your emoji on a message.
 */
class EmojiController extends Controller
{
    use ApiResponse;

    private const REFUSALS = [
        EmojiService::NOT_FOUND => 'Message not found.',
        EmojiService::NOT_FRIENDS => 'You can only react in chats with friends.',
        EmojiService::ONE_TIME => 'One-time media cannot get emoji.',
    ];

    public function __construct(private readonly EmojiService $emojis)
    {
        parent::__construct();
    }

    /**
     * {type: single|group, message_id, emoji: string|null}. Null takes yours
     * off. Returns all emoji now on the message.
     */
    public function update(Request $request): JsonResponse
    {
        $data = $request->validate([
            'type' => ['required', 'in:single,group'],
            'message_id' => ['required', 'integer'],
            // An emoji, not words: up to 16 characters (family and flag
            // emoji are several), no letters.
            'emoji' => ['present', 'nullable', 'string', 'max:16', 'not_regex:/[A-Za-z]/'],
        ]);
        $result = $this->emojis->set(
            $request->user('api'),
            $data['type'],
            (int) $data['message_id'],
            $data['emoji'],
        );
        if (is_int($result)) {
            return $this->error([], self::REFUSALS[$result], $result);
        }

        return $this->success(['emojis' => $result], 'Saved.');
    }
}
