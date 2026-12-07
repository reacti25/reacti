<?php

namespace Tests;

use App\Models\User;
use Illuminate\Foundation\Testing\TestCase as BaseTestCase;
use Illuminate\Support\Facades\DB;

/**
 * Shared base test case for the backend suite.
 *
 * Every Feature and Unit test in `backend/tests` extends this class,
 * which in turn extends Laravel's framework `TestCase` to boot the
 * application for each test.
 */
abstract class TestCase extends BaseTestCase
{
    /**
     * Make two users friends, the way accepting a request does: one row in
     * each direction. Reacti only lets friends message each other, so any
     * test that sends, forwards or builds a group needs this first.
     *
     * @param  User  $a  One user.
     * @param  User  ...$others  The users who become $a's friends.
     */
    protected function makeFriends(User $a, User ...$others): void
    {
        foreach ($others as $b) {
            DB::table('friends')->insert([
                ['user_id' => $a->id, 'friend_id' => $b->id, 'created_at' => now(), 'updated_at' => now()],
                ['user_id' => $b->id, 'friend_id' => $a->id, 'created_at' => now(), 'updated_at' => now()],
            ]);
        }
    }
}
