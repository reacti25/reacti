<?php

namespace App\Services;

use App\Exceptions\ApiException;
use Illuminate\Support\Facades\RateLimiter;

/**
 * Caps wrong guesses of an emailed 4-digit code (sign-up and password reset).
 *
 * A 4-digit code has only 10,000 values, so guesses are capped per email as
 * well as per IP address. After {@see self::MAX_WRONG}
 * wrong codes for one email and purpose, every further attempt is refused
 * with 429 until the window passes, even with the right code. Asking for a
 * new code does not reset the count, or the limit would be easy to sidestep.
 *
 * The counters live in the cache store, which is why deploys must not run
 * `cache:clear`.
 */
final class OtpAttemptGuard
{
    /** Wrong codes allowed per email and purpose inside one window. */
    public const MAX_WRONG = 5;

    /** Window length in seconds (15 minutes). */
    public const WINDOW_SECONDS = 900;

    /**
     * Refuse the attempt when this email has used up its wrong guesses.
     *
     * @param  string  $purpose  Which code: 'register' or 'reset'.
     * @param  string  $email  The email the code was sent to.
     *
     * @throws ApiException 429 while the email is locked.
     */
    public static function ensureNotLocked(string $purpose, string $email): void
    {
        if (RateLimiter::tooManyAttempts(self::key($purpose, $email), self::MAX_WRONG)) {
            throw new ApiException('Too many wrong codes. Please wait 15 minutes, then ask for a new code.', 429);
        }
    }

    /**
     * Count one wrong code for this email and purpose.
     *
     * @param  string  $purpose  Which code: 'register' or 'reset'.
     * @param  string  $email  The email the code was sent to.
     */
    public static function recordWrong(string $purpose, string $email): void
    {
        RateLimiter::hit(self::key($purpose, $email), self::WINDOW_SECONDS);
    }

    /**
     * Forget the wrong-code count after a successful verification.
     *
     * @param  string  $purpose  Which code: 'register' or 'reset'.
     * @param  string  $email  The email the code was sent to.
     */
    public static function clear(string $purpose, string $email): void
    {
        RateLimiter::clear(self::key($purpose, $email));
    }

    /** Cache key for one email and purpose; emails are compared case-insensitively. */
    private static function key(string $purpose, string $email): string
    {
        return 'otp-wrong:'.$purpose.':'.strtolower($email);
    }
}
