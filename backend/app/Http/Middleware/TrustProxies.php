<?php

namespace App\Http\Middleware;

use Illuminate\Http\Middleware\TrustProxies as Middleware;

/**
 * Trust the proxies named in TRUSTED_PROXIES (`*`, or a comma-separated list
 * of IPs/CIDRs) at request time. Trust no proxy unless told: an unset or
 * empty value believes no X-Forwarded-* header, which is how the Hostinger
 * server has always run.
 *
 * On AWS, TLS ends at the load balancer in front of PHP. Without trusting
 * it, Laravel sees plain HTTP from the load balancer's address, so every
 * generated URL would say http:// and ip() would be the load balancer,
 * putting every user in one login-throttle bucket (AWS plan, step 1.8).
 * Read from config here rather than in bootstrap/app.php because that
 * closure runs before the environment is loaded.
 */
class TrustProxies extends Middleware
{
    /**
     * The proxies to trust for this request, from `app.trusted_proxies`.
     *
     * @return array<int, string>|string `*` for the calling address, else the
     *                                   listed IPs/CIDRs; an empty list trusts none.
     */
    protected function proxies(): array|string|null
    {
        $proxies = config('app.trusted_proxies');

        return $proxies === '*' ? '*' : array_values(array_filter(array_map('trim', explode(',', (string) $proxies))));
    }
}
