<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Symfony\Component\HttpFoundation\Response;
use Tymon\JWTAuth\Exceptions\JWTException;
use Tymon\JWTAuth\JWTGuard;

/**
 * Signs out every device whose login token predates the account's last
 * password change or reset.
 *
 * A stale token is blacklisted and the guard forgets its user, so `auth:api`
 * answers 401 as for any logged-out token; public routes are unaffected. The
 * device that changed the password keeps its token (see {@see keep()}).
 */
class RejectTokensFromBeforePasswordChange
{
    /**
     * Blacklist the request's token when it was issued before the password
     * last changed.
     *
     * @param  Request  $request  The incoming request.
     * @param  Closure  $next  The rest of the pipeline.
     */
    public function handle(Request $request, Closure $next): Response
    {
        /** @var JWTGuard $guard */
        $guard = auth('api');
        if (! $request->bearerToken() || ! $user = $guard->user()) {
            return $next($request);
        }

        $changedAt = $user->password_changed_at;
        if ($changedAt) {
            try {
                $payload = $guard->payload();
            } catch (JWTException) {
                return $next($request);
            }

            if ($payload->get('iat') < $changedAt->timestamp && ! Cache::has(self::keepKey($payload->get('jti')))) {
                $guard->invalidate();
                $guard->forgetUser();
            }
        }

        return $next($request);
    }

    /**
     * Keep the current request's token working after a password change, so
     * the device that changed it stays signed in.
     */
    public static function keep(): void
    {
        /** @var JWTGuard $guard */
        $guard = auth('api');
        try {
            $payload = $guard->payload();
        } catch (JWTException) {
            return; // no token on this request: nothing to keep
        }
        Cache::put(self::keepKey($payload->get('jti')), true, now()->setTimestamp($payload->get('exp')));
    }

    /** Cache key marking one token as kept through a password change. */
    private static function keepKey(string $jti): string
    {
        return 'pw-keep:'.$jti;
    }
}
