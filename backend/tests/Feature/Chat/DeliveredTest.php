<?php

namespace Tests\Feature\Chat;

use App\Events\MessageDeliveredEvent;
use App\Models\Chat;
use App\Models\Room;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Event;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * "Delivered", the middle tick (WhatsApp's two grey ticks): a message is
 * delivered once the receiver's app has fetched its chat list, which it does
 * on open, on resume and whenever it hears of a new message.
 */
class DeliveredTest extends TestCase
{
    use RefreshDatabase;

    #[Test]
    public function fetching_the_chat_list_marks_waiting_messages_delivered_and_tells_the_sender(): void
    {
        Event::fake([MessageDeliveredEvent::class]);
        [$bob, $alice] = User::factory()->count(2)->create();
        $room = Room::factory()->between($bob, $alice)->create();
        $waiting = Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'room_id' => $room->id, 'status' => 'sent',
        ]);
        $alreadyRead = Chat::factory()->create([
            'sender_id' => $bob->id, 'receiver_id' => $alice->id, 'room_id' => $room->id, 'status' => 'read',
        ]);
        $mine = Chat::factory()->create([
            'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id, 'status' => 'sent',
        ]);

        $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->assertOk();

        $this->assertSame('delivered', $waiting->fresh()->status);
        $this->assertSame('read', $alreadyRead->fresh()->status, 'read is never moved back');
        $this->assertSame('sent', $mine->fresh()->status, 'only messages TO the fetcher');
        Event::assertDispatched(
            MessageDeliveredEvent::class,
            fn ($e) => $e->roomId === $room->id && $e->userId === $alice->id,
        );
    }

    #[Test]
    public function nothing_waiting_means_no_event(): void
    {
        Event::fake([MessageDeliveredEvent::class]);
        $alice = User::factory()->create();

        $this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->assertOk();

        Event::assertNotDispatched(MessageDeliveredEvent::class);
    }
}
