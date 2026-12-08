<?php

namespace App\Services;

use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Your own @name, with Instagram's rules (approved plan, phase 3):
 * 3 to 20 small letters, numbers, dots and underscores, starting with a
 * letter, no dot at the end and no two in a row; @Achia and @achia are one
 * name; reserved and rude names are refused; one change in 14 days (Achia,
 * 2026-12-09), and an
 * old name stays yours for 14 days. Stored with its "@", as always.
 */
class UsernameService
{
    public const HOLD_DAYS = 14;

    public const MAX_CHANGES = 1;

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

    /** Why $user may not take $name (normalized), or null when they may. */
    public function problem(User $user, string $name): ?string
    {
        if (strlen($name) < 3 || strlen($name) > 20) {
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
        if ($this->takenByOther($user, $name)) {
            return 'That @name is taken.';
        }
        if ($this->recentChanges($user) >= self::MAX_CHANGES) {
            return 'You can change your @name once in 14 days.';
        }

        return null;
    }

    /** Takes $name (normalized and allowed) for $user, keeping the old one on hold. */
    public function change(User $user, string $name): string
    {
        $new = '@'.$name;
        if ($user->username === $new) {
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

    /** In use by someone else, or someone's old name still on hold. */
    private function takenByOther(User $user, string $name): bool
    {
        $at = '@'.$name;

        return User::whereRaw('LOWER(username) = ?', [$at])->where('id', '!=', $user->id)->exists()
            || DB::table('username_changes')
                ->where('old_username', $at)
                ->where('user_id', '!=', $user->id)
                ->where('created_at', '>', now()->subDays(self::HOLD_DAYS))
                ->exists();
    }

    private function recentChanges(User $user): int
    {
        return DB::table('username_changes')
            ->where('user_id', $user->id)
            ->where('created_at', '>', now()->subDays(self::HOLD_DAYS))
            ->count();
    }
}
