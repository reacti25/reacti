<?php

namespace Tests\Feature\Group;

use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageDeletion;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * The group Media tab never shows what the thread keeps sealed.
 *
 * Opening a sealed photo is what records the viewer's reaction, so a
 * photo or video they have not opened must not appear in the gallery, and
 * another member's reaction stays locked until they reacted to its
 * original. Before this, the gallery returned every file in the group.
 */
class GroupMediaTabSealedTest extends TestCase
{
    use RefreshDatabase;

    private User $amy;

    private User $ben;

    private User $cat;

    private Group $group;

    protected function setUp(): void
    {
        parent::setUp();
        [$this->amy, $this->ben, $this->cat] = User::factory()->count(3)->create();
        $this->group = Group::factory()->create(['created_by' => $this->amy->id]);
        foreach ([$this->amy, $this->ben, $this->cat] as $u) {
            GroupMember::factory()->create(['group_id' => $this->group->id, 'user_id' => $u->id]);
        }
    }

    /** A media message in the group from $from. */
    private function media(User $from, array $extra = []): GroupMessage
    {
        return GroupMessage::factory()->create(array_merge([
            'group_id' => $this->group->id,
            'sender_id' => $from->id,
            'file' => 'uploads/group_message/'.uniqid().'.jpg',
            'message_type' => 'normal',
        ], $extra));
    }

    /** A reaction from $from to $original. */
    private function reaction(User $from, GroupMessage $original): GroupMessage
    {
        return $this->media($from, ['message_type' => 'reaction', 'reply_to_message_id' => $original->id]);
    }

    /** Record that $viewer opened $message. */
    private function opened(User $viewer, GroupMessage $message): void
    {
        DB::table('group_message_user_statuses')->insert([
            'message_id' => $message->id,
            'user_id' => $viewer->id,
            'is_viewed' => true,
            'is_blurred' => false,
        ]);
    }

    /** The ids in $viewer's gallery. */
    private function gallery(User $viewer): array
    {
        return collect($this->actingAs($viewer, 'api')
            ->getJson("/api/auth/group/{$this->group->id}/messages/media")
            ->assertOk()
            ->json('data.media'))->pluck('id')->all();
    }

    #[Test]
    public function an_unopened_photo_is_not_in_the_gallery(): void
    {
        $photo = $this->media($this->amy);

        $this->assertNotContains($photo->id, $this->gallery($this->ben));
        $this->assertContains($photo->id, $this->gallery($this->amy), 'the sender sees their own');

        $this->opened($this->ben, $photo);
        $this->assertContains($photo->id, $this->gallery($this->ben));
    }

    #[Test]
    public function a_reaction_stays_locked_until_you_react(): void
    {
        $photo = $this->media($this->amy);
        $bensFace = $this->reaction($this->ben, $photo);

        $this->assertContains($bensFace->id, $this->gallery($this->amy), 'the photo sender sees every reaction');
        $this->assertContains($bensFace->id, $this->gallery($this->ben), 'your own reaction');
        $this->assertNotContains($bensFace->id, $this->gallery($this->cat), 'locked: Cat has not reacted');

        $this->reaction($this->cat, $photo);
        $this->assertContains($bensFace->id, $this->gallery($this->cat), 'unlocked by reacting');
    }

    #[Test]
    public function a_photo_you_deleted_for_yourself_is_gone(): void
    {
        $photo = $this->media($this->amy);
        $this->opened($this->ben, $photo);
        GroupMessageDeletion::create(['message_id' => $photo->id, 'user_id' => $this->ben->id]);

        $this->assertNotContains($photo->id, $this->gallery($this->ben));
    }
}
