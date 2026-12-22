<?php

namespace Tests\Unit\Resources;

use App\Http\Resources\CombinedChatResource;
use Illuminate\Http\Request;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * The time fields of one chat-list row: the old relative text stays for
 * old apps, and `last_message_at` carries the exact moment as ISO 8601 UTC
 * so new apps can show it in the phone's own clock style.
 */
class CombinedChatResourceTest extends TestCase
{
    /**
     * One row as the chat-list query gives it, with [$time] as the last
     * message's time.
     *
     * @param  string|null  $time  The last message's time, or null.
     * @return array<string, mixed>
     */
    private function row(?string $time): array
    {
        return (new CombinedChatResource([
            'type' => 'chat',
            'id' => 7,
            'name' => 'Dana',
            'avatar' => null,
            'last_message' => 'hi',
            'last_message_time' => $time,
        ]))->toArray(Request::create('/'));
    }

    #[Test]
    public function the_last_message_time_is_also_sent_as_an_exact_utc_moment(): void
    {
        $row = $this->row('2026-12-20 22:04:05');

        $this->assertSame('2026-12-20T22:04:05Z', $row['last_message_at']);
        // The old relative text is still there for apps that read it.
        $this->assertIsString($row['last_message_time']);
    }

    #[Test]
    public function a_chat_with_no_message_has_no_time_at_all(): void
    {
        $row = $this->row(null);

        $this->assertNull($row['last_message_at']);
        $this->assertNull($row['last_message_time']);
    }
}
