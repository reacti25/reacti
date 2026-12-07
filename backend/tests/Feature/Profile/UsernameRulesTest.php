<?php

namespace Tests\Feature\Profile;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * The @name rules from the plan (Instagram's, mostly): length, letters,
 * reserved and rude names, one name whatever the capitals, two changes in
 * 14 days, and an old name held for 14 days.
 */
class UsernameRulesTest extends TestCase
{
    use RefreshDatabase;

    private function rename(User $user, string $name)
    {
        return $this->actingAs($user, 'api')->postJson('/api/update-username', ['username' => $name]);
    }

    #[Test]
    public function names_outside_the_rules_are_refused_with_a_reason(): void
    {
        $user = User::factory()->create(['username' => '@dana']);
        foreach (['ab', str_repeat('a', 21), '1dana', 'dana.', 'da..na', 'da-na', 'דנה', 'support', 'reacti_team', 'bigshitter'] as $bad) {
            $this->rename($user, $bad)->assertStatus(422)->assertJsonPath('success', false);
        }
        $this->rename($user, 'dana.levi_2')->assertOk()->assertJsonPath('data', '@dana.levi_2');
    }

    #[Test]
    public function capitals_do_not_make_a_different_name(): void
    {
        User::factory()->create(['username' => '@achia']);
        $this->rename(User::factory()->create(), 'Achia')->assertStatus(422);
    }

    #[Test]
    public function two_changes_in_fourteen_days(): void
    {
        $user = User::factory()->create(['username' => '@one']);
        $this->rename($user, 'two')->assertOk();
        $this->rename($user, 'three')->assertOk();
        $this->rename($user, 'four')->assertStatus(422)
            ->assertJsonPath('message', 'You can change your @name twice in 14 days.');

        $this->travel(15)->days();
        $this->rename($user, 'four')->assertOk();
    }

    #[Test]
    public function an_old_name_stays_yours_for_fourteen_days(): void
    {
        $dana = User::factory()->create(['username' => '@dana']);
        $this->rename($dana, 'dana_new')->assertOk();

        $other = User::factory()->create();
        $this->rename($other, 'dana')->assertStatus(422);
        $this->rename($dana, 'dana')->assertOk();
    }
}
