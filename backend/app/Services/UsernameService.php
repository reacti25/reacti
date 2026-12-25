<?php

namespace App\Services;

use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Your own @name, with Instagram's rules (approved plan, phase 3):
 * 3 to 20 small letters, numbers, dots and underscores, starting with a
 * letter, no dot at the end and no two in a row; @Achia and @achia are one
 * name; reserved and rude names are refused; one change in 14 days (Achia,
 * 2026-12-09), and an
 * old name stays yours for 14 days. Stored with its "@", as always.
 *
 * Sign-up (2026-12-24): the account starts with a suggested name
 * ({@see suggest()}) and one free pick that is not counted as a change
 * ({@see openFirstPick()}).
 */
class UsernameService
{
    public const HOLD_DAYS = 14;

    public const MAX_CHANGES = 1;

    private const MAX_LENGTH = 20;

    /** How long the free first pick stays open after sign-up. */
    private const FIRST_PICK_SECONDS = 3600;

    private const RESERVED = [
        'reacti', 'support', 'admin', 'help', 'official', 'team', 'staff',
        'security', 'system', 'moderator',
    ];

    // ponytail: a short list, as planned; a real filter if abuse shows up.
    private const RUDE = ['fuck', 'shit', 'bitch', 'cunt', 'nigger', 'nazi', 'porn', 'whore'];

    /** "Dana.Levi" or "@dana.levi" to "dana.levi". */
    public function normalize(string $name): string
    {
        return mb_strtolower(ltrim(trim($name), '@'));
    }

    /**
     * Why $user may not change to $name (normalized), or null when they may.
     *
     * The limit of one change in 14 days is skipped while the free first
     * pick from sign-up is open ({@see openFirstPick()}).
     */
    public function problem(User $user, string $name): ?string
    {
        $problem = $this->nameProblem($user, $name);
        if ($problem !== null || Cache::has($this->firstPickKey($user))) {
            return $problem;
        }

        return $this->recentChanges($user) >= self::MAX_CHANGES
            ? 'You can change your @name once in 14 days.'
            : null;
    }

    /**
     * What is wrong with $name (normalized) itself for $user (null for someone
     * without an account yet), or null when it is well formed and free. Says
     * nothing about how often they may change; the live "is it free?" check
     * uses this so it never reports the limit.
     */
    public function nameProblem(?User $user, string $name): ?string
    {
        return $this->shapeProblem($name)
            ?? ($this->takenByOther($user->id ?? 0, $name) ? 'That @name is taken.' : null);
    }

    /**
     * Lets $user choose their @name once without it counting as a change.
     *
     * Called when the account is created: the name they have then is only
     * our suggestion, so replacing it must not use up the one change in 14
     * days, and the suggestion is not kept on hold for them.
     */
    public function openFirstPick(User $user): void
    {
        // ponytail: an hour in the cache instead of a column. Someone who
        // leaves the screen for longer picks as a normal change (it uses the
        // allowance). Move to a users column if that proves too short.
        Cache::put($this->firstPickKey($user), true, self::FIRST_PICK_SECONDS);
    }

    /**
     * A free, well formed @name built from a person's name, as stored
     * (with the "@"): "Dana Levi" gives "@dana_levi", then "@dana_levi4821"
     * when that is taken.
     *
     * Names that leave nothing usable (other alphabets, too short, reserved
     * or rude) fall back to "@user" plus digits.
     */
    public function suggest(string $firstName, ?string $lastName): string
    {
        $base = substr((string) preg_replace('/^[^a-z]+/', '', Str::slug("{$firstName} {$lastName}", '_')), 0, self::MAX_LENGTH);
        if ($this->shapeProblem($base) !== null) {
            $base = 'user'.random_int(1000, 9999);
        }

        $name = $base;
        // Random digits, not a counter: a counter tells a stranger how many
        // people share a name, and costs one query per earlier namesake.
        while ($this->takenByOther(0, $name)) {
            $name = substr($base, 0, self::MAX_LENGTH - 4).random_int(1000, 9999);
        }

        return '@'.$name;
    }

    /** Why $name (normalized) breaks the writing rules, or null when it is fine. */
    private function shapeProblem(string $name): ?string
    {
        if (strlen($name) < 3 || strlen($name) > self::MAX_LENGTH) {
            return 'Your @name needs 3 to 20 characters.';
        }
        if (! preg_match('/^[a-z][a-z0-9._]*$/', $name) || str_ends_with($name, '.') || str_contains($name, '..')) {
            return 'Use small English letters, numbers, dots and underscores, starting with a letter.';
        }
        if (in_array($name, self::RESERVED, true) || str_starts_with($name, 'reacti')) {
            return 'That @name is reserved.';
        }
        foreach (self::RUDE as $word) {
            if (str_contains($name, $word)) {
                return 'Please choose another @name.';
            }
        }

        return null;
    }

    /** Takes $name (normalized and allowed) for $user, keeping the old one on hold. */
    public function change(User $user, string $name): string
    {
        $new = '@'.$name;
        // Pulled before the same-name return, so keeping the suggestion
        // also closes the free pick.
        $freeFirstPick = (bool) Cache::pull($this->firstPickKey($user));
        if ($user->username === $new) {
            return $new;
        }
        if ($freeFirstPick) {
            $user->update(['username' => $new]);

            return $new;
        }
        DB::table('username_changes')->insert([
            'user_id' => $user->id,
            'old_username' => (string) $user->username,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
        $user->update(['username' => $new]);

        return $new;
    }

    /**
     * In use by someone else, or someone's old name still on hold.
     *
     * @param  int  $exceptUserId  Whose own names do not count; 0 for nobody.
     */
    private function takenByOther(int $exceptUserId, string $name): bool
    {
        $at = '@'.$name;

        return User::whereRaw('LOWER(username) = ?', [$at])->where('id', '!=', $exceptUserId)->exists()
            || DB::table('username_changes')
                ->where('old_username', $at)
                ->where('user_id', '!=', $exceptUserId)
                ->where('created_at', '>', now()->subDays(self::HOLD_DAYS))
                ->exists();
    }

    /** Cache key of $user's open free first pick. */
    private function firstPickKey(User $user): string
    {
        return "username_first_pick_{$user->id}";
    }

    /** How many changes $user made inside the 14 days. */
    private function recentChanges(User $user): int
    {
        return DB::table('username_changes')
            ->where('user_id', $user->id)
            ->where('created_at', '>', now()->subDays(self::HOLD_DAYS))
            ->count();
    }
}
