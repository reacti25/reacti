<?php

namespace App\Services;

use App\Exceptions\ApiException;
use App\Http\Controllers\Api\Auth\AuthenticationController;
use App\Mail\EmailVerifyMail;
use App\Models\FirebaseTokens;
use App\Models\User;
use Carbon\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Tymon\JWTAuth\Facades\JWTAuth;

/**
 * Business logic for signing up and logging in, by email and password or
 * with Google and Apple.
 *
 * Extracted from {@see AuthenticationController}
 * so the controller only validates input and shapes responses. Expected
 * business-rule failures are raised as {@see ApiException} with the same
 * status code the controller previously returned inline.
 */
class AuthService
{
    /** Sign-ups counted against one phone are those of the last 30 days. */
    private const DEVICE_LIMIT_DAYS = 30;

    /**
     * @param  UsernameService  $usernames  Suggests the first @name and opens the free pick.
     * @param  SocialTokenVerifier  $socialTokens  Checks a Google or Apple sign-in proof.
     * @param  AppleLinkService  $appleLinks  Keeps what cancels the Apple link when the account is deleted.
     */
    public function __construct(
        private UsernameService $usernames,
        private SocialTokenVerifier $socialTokens,
        private AppleLinkService $appleLinks,
    ) {}

    /**
     * Refuse a sign-up from a phone that already opened too many accounts.
     *
     * The code goes to an email address and those are free to make, so the
     * phone is what limits one person to a few accounts. Old app builds
     * send no id and are not limited.
     *
     * @param  string|null  $deviceId  The phone's id as the app sent it.
     *
     * @throws ApiException 429 when the phone reached the limit.
     */
    private function ensureDeviceMaySignUp(?string $deviceId): void
    {
        $limit = (int) config('reacti.signup_limit_per_device');
        if ($limit <= 0 || $deviceId === null || $deviceId === '') {
            return;
        }

        // ponytail: the id is whatever the app reports. iOS gives a new one
        // after all our apps are removed, so a determined person gets past
        // this by reinstalling. Add app attestation if that shows up.
        $recent = User::where('signup_device_id', $deviceId)
            ->where('created_at', '>=', now()->subDays(self::DEVICE_LIMIT_DAYS))
            ->count();
        if ($recent >= $limit) {
            throw new ApiException('Too many accounts were created on this phone. Please log in to one of them, or try again later.', 429);
        }
    }

    /**
     * Begin registration: cache the pending account and email an OTP.
     *
     * No `users` row is created — the submitted fields (password already
     * hashed) are parked in the cache under `register_data_{email}` for
     * 5 minutes. A 2-minute throttle key blocks OTP spamming.
     *
     * @param  array  $data  Validated body: first_name, last_name, email,
     *                       phone, password, device_id (optional).
     * @return array ['email', 'expires_in', 'username'].
     *
     * @throws ApiException 429 while the OTP cooldown is still active, or
     *                      when the phone reached its limit of new accounts.
     */
    public function register(array $data): array
    {
        $email = strtolower(trim($data['email']));

        // Refuse a fresh OTP until the 2-minute cooldown key has expired.
        if (Cache::has("register_otp_{$email}")) {
            $remainingTime = Cache::get("register_otp_time_{$email}") - now()->timestamp;
            if ($remainingTime > 0) {
                throw new ApiException("Please wait {$remainingTime} seconds before requesting a new OTP.", 429);
            }
        }

        $this->ensureDeviceMaySignUp($data['device_id'] ?? null);

        // Only a suggestion: the app offers one free change right after the
        // code is confirmed. last_name is nullable in UserRegisterRequest, so
        // it may be absent from the validated payload.
        $username = $this->usernames->suggest($data['first_name'], $data['last_name'] ?? null);

        $otp = random_int(1000, 9999);
        $otpExpiresAt = now()->addMinutes(5);

        $cacheData = [
            'first_name' => $data['first_name'],
            // last_name and phone are nullable in UserRegisterRequest, so
            // they may be absent from the validated payload.
            'last_name' => $data['last_name'] ?? null,
            'email' => $email,
            'phone' => $data['phone'] ?? null,
            // Validated by UserRegisterRequest's age rule before it gets here;
            // ride the cache so it survives the OTP step onto the user row.
            'date_of_birth' => $data['date_of_birth'] ?? null,
            'password' => Hash::make($data['password']),
            'username' => $username,
            // Null from app builds that do not send it yet.
            'signup_device_id' => $data['device_id'] ?? null,
            'otp' => $otp,
            'otp_expires_at' => $otpExpiresAt,
            'attempts' => 0,
        ];

        Cache::put("register_otp_{$email}", $otp, 300);
        Cache::put("register_data_{$email}", $cacheData, 300);
        Cache::put("register_otp_time_{$email}", now()->addMinutes(2)->timestamp, 120);

        Mail::to($email)->send(new EmailVerifyMail(
            $otp,
            $data['first_name'] ?? 'User',
            'Your Reacti sign-up code'
        ));

        return [
            'email' => $email,
            'expires_in' => '5 minutes',
            'username' => $username,
        ];
    }

    /**
     * Re-issue a registration OTP for an in-progress signup.
     *
     * Only works while the `register_data_{email}` cache entry is alive.
     *
     * @param  string|null  $email  Email of the pending registration.
     * @param  string|null  $firstName  Name used in the email greeting.
     * @return array ['email', 'otp'].
     *
     * @throws ApiException 404 when there is no pending registration.
     */
    public function resendRegisterOtp(?string $email, ?string $firstName): array
    {
        $cachedData = Cache::get("register_data_{$email}");

        if (! $cachedData) {
            throw new ApiException('No pending registration found. Please register again.', 404);
        }

        // random_int is the CSPRNG; rand() is not cryptographically
        // secure and must not generate OTPs.
        $otp = random_int(1000, 9999);
        $otpExpiresAt = Carbon::now()->addMinutes(5);

        $cachedData['otp'] = $otp;
        $cachedData['otp_expires_at'] = $otpExpiresAt;

        Cache::put("register_otp_{$email}", $otp, 300);
        Cache::put("register_data_{$email}", $cachedData, 300);

        Mail::to($email)->send(new EmailVerifyMail($otp, $firstName ?? 'User', 'Your Reacti sign-up code'));

        // The OTP is delivered only by email — never returned in the
        // response body.
        return [
            'email' => $email,
        ];
    }

    /**
     * Confirm the registration OTP and create the user account.
     *
     * The only place a `users` row is created during signup. The cached
     * password is already hashed, so it is stored verbatim. On success
     * the registration cache keys are purged and a JWT is attached.
     *
     * @param  string  $email  Email of the pending registration.
     * @param  string  $otp  The 4-digit OTP submitted by the client.
     * @return User The created user, with `token` and `is_new_user` set.
     *
     * @throws ApiException 404 (no pending data), 403 (wrong/expired OTP) or
     *                      429 (too many wrong codes, see {@see OtpAttemptGuard}).
     */
    public function verifyEmail(string $email, string $otp): User
    {
        OtpAttemptGuard::ensureNotLocked('register', $email);

        $cachedOtp = Cache::get("register_otp_{$email}");
        $cachedData = Cache::get("register_data_{$email}");

        if (! $cachedData || ! $cachedOtp) {
            throw new ApiException('No registration data found or OTP expired. Please register again.', 404);
        }

        if ($cachedOtp != $otp) {
            OtpAttemptGuard::recordWrong('register', $email);
            throw new ApiException('Invalid OTP. Please try again.', 403);
        }

        if (Carbon::parse($cachedData['otp_expires_at'])->isPast()) {
            throw new ApiException('OTP has expired. Please request a new one.', 403);
        }

        // Checked again here: several sign-ups can wait for their code at
        // the same time, and only this step creates the account.
        $this->ensureDeviceMaySignUp($cachedData['signup_device_id'] ?? null);

        // Password is already hashed in the cache, so it is assigned directly.
        $user = User::create([
            'first_name' => $cachedData['first_name'],
            'last_name' => $cachedData['last_name'],
            'username' => $cachedData['username'],
            'email' => $cachedData['email'],
            'phone' => $cachedData['phone'],
            // Older cache entries (written before the age gate shipped) have
            // no key — null rather than a crash mid-signup.
            'date_of_birth' => $cachedData['date_of_birth'] ?? null,
            'password' => $cachedData['password'],
            'otp_verified_at' => now(),
            'status' => 'active',
            'signup_device_id' => $cachedData['signup_device_id'] ?? null,
        ]);
        $this->usernames->openFirstPick($user);

        Cache::forget("register_otp_{$email}");
        Cache::forget("register_data_{$email}");
        Cache::forget("register_otp_time_{$email}");
        OtpAttemptGuard::clear('register', $email);

        $token = JWTAuth::fromUser($user);

        $user->token = $token;
        $user->is_new_user = empty($user->first_name) || empty($user->last_name);
        // Tells the app this server offers the free @name pick; an app that
        // talks to an older server sees no marker and skips that screen.
        $user->setAttribute('can_pick_username', true);

        return $user;
    }

    /**
     * Authenticate a user and issue a JWT.
     *
     * Rejects unknown/inactive emails, unverified accounts, and wrong
     * passwords. On success the user is logged into the `api` guard,
     * and `last_activity_at` is bumped.
     *
     * @param  array  $credentials  Validated body: email, password.
     * @return array Login payload: id, names, username, email, role,
     *               avatar, token, last_activity_at.
     *
     * @throws ApiException 401 for unverified email or invalid credentials.
     */
    public function login(array $credentials): array
    {
        $email = trim(strtolower($credentials['email']));
        $password = $credentials['password'];

        $user = User::where('email', $email)
            ->where('status', 'active')
            ->first();

        $errors = [];

        if (! $user) {
            $errors[] = 'Invalid email.';
        } else {
            if (! $user->otp_verified_at) {
                throw new ApiException('Please verify your email before logging in.', 401);
            }

            if (! Hash::check($password, $user->password)) {
                $errors[] = 'Invalid password.';
            }
        }

        if (! empty($errors)) {
            $message = count($errors) === 1
                ? $errors[0]
                : 'Invalid email or password.';

            throw new ApiException($message, 401);
        }

        return $this->startSession($user);
    }

    /**
     * Log in, or sign up, with a Google or Apple account.
     *
     * A known account logs in. An account with the same email is linked and
     * logs in. For a new person the first call only answers that a sign-up is
     * needed, with a suggested @name; the app shows one screen (the birthday,
     * that @name, and the name when the provider gave none) and calls again.
     *
     * @param  array  $data  Validated body: provider, id_token, and optional
     *                       authorization_code (Apple only), device_id,
     *                       date_of_birth, first_name, last_name, username.
     * @return array The {@see login()} payload plus signup_required (false); or
     *               signup_required (true) with the first_name and last_name
     *               the provider knows and a free username to start from.
     *
     * @throws ApiException 401 (bad proof), 403 (account not active), 404
     *                      (provider switched off), 409 (email needs its own
     *                      password), 422 (no email, or an @name that is taken
     *                      or badly formed) or 429 (phone limit).
     */
    public function socialLogin(array $data): array
    {
        $provider = $data['provider'];
        $identity = $this->socialTokens->verify($provider, $data['id_token']);

        $user = User::where("{$provider}_id", $identity['id'])->first()
            ?? $this->linkByEmail($provider, $identity);

        if ($user) {
            if ($user->status !== 'active') {
                throw new ApiException('This account is not active.', 403);
            }
            $this->appleLinks->remember($user, $data['authorization_code'] ?? null);

            return $this->startSession($user) + ['signup_required' => false];
        }

        $this->ensureDeviceMaySignUp($data['device_id'] ?? null);
        if (empty($data['date_of_birth'])) {
            return [
                'signup_required' => true,
                'first_name' => $identity['first_name'],
                'last_name' => $identity['last_name'],
                // Apple tells the name only to the phone, so the app sends it.
                'username' => $this->usernames->suggest(
                    $data['first_name'] ?? $identity['first_name'] ?? '',
                    $data['last_name'] ?? $identity['last_name'],
                ),
            ];
        }

        $user = $this->createSocialUser($identity, $data);
        $this->appleLinks->remember($user, $data['authorization_code'] ?? null);

        return $this->startSession($user) + ['signup_required' => false];
    }

    /**
     * Connect a Google or Apple account to the Reacti account with its email.
     *
     * @param  string  $provider  'google' or 'apple'.
     * @param  array  $identity  From {@see SocialTokenVerifier::verify()}.
     * @return User|null The linked account, or null when nobody has this email.
     *
     * @throws ApiException 422 when there is no checked email, 409 when the
     *                      provider cannot vouch for who owns it today.
     */
    private function linkByEmail(string $provider, array $identity): ?User
    {
        if ($identity['email'] === null) {
            throw new ApiException('We need a confirmed email address to sign you in.', 422);
        }

        $user = User::where('email', $identity['email'])->first();
        if (! $user) {
            return null;
        }
        if (! $identity['owns_email']) {
            throw new ApiException('This email already has an account. Please log in with your password.', 409);
        }

        $changes = ["{$provider}_id" => $identity['id'], "is_{$provider}_signin" => true];
        if (! $user->otp_verified_at) {
            // Nobody proved this email before, so the password may belong to
            // somebody else. The person who just proved it starts without one,
            // and sessions opened before now end.
            $changes += ['password' => null, 'password_changed_at' => now(), 'otp_verified_at' => now()];
        }
        $user->update($changes);

        return $user;
    }

    /**
     * Create the account of a new person who came with Google or Apple.
     *
     * @param  array  $identity  From {@see SocialTokenVerifier::verify()}.
     * @param  array  $data  Validated body with date_of_birth, first_name and username.
     * @return User The new account, without a password ("Forgot password" can set one).
     *
     * @throws ApiException 422 when the @name is taken or badly formed.
     */
    private function createSocialUser(array $identity, array $data): User
    {
        $provider = $data['provider'];
        $username = $this->usernames->normalize($data['username']);
        // ponytail: two people sending one @name in the same instant means a
        // 500 for the second (unique index); trying again says "taken".
        $problem = $this->usernames->nameProblem(null, $username);
        if ($problem !== null) {
            throw new ApiException($problem, 422);
        }

        $user = User::create([
            'first_name' => $data['first_name'],
            'last_name' => $data['last_name'] ?? null,
            'username' => '@'.$username,
            'email' => $identity['email'],
            'date_of_birth' => $data['date_of_birth'],
            "{$provider}_id" => $identity['id'],
            "is_{$provider}_signin" => true,
            'otp_verified_at' => now(),
            'status' => 'active',
            'signup_device_id' => $data['device_id'] ?? null,
        ]);

        // An email sign-up for this address may still wait for its code;
        // confirming it now would collide with this account.
        Cache::forget("register_otp_{$identity['email']}");
        Cache::forget("register_data_{$identity['email']}");

        // The role and other defaults come from the database.
        return $user->refresh();
    }

    /**
     * Log a user in on the `api` guard and build the answer the app stores.
     *
     * @param  User  $user  Someone who already proved who they are.
     * @return array Login payload: id, names, username, email, role,
     *               avatar, token, last_activity_at.
     */
    private function startSession(User $user): array
    {
        auth('api')->login($user);

        $user->update(['last_activity_at' => now()]);
        $user->makeHidden(['password', 'otp', 'reset_password_token']);

        return [
            'id' => $user->id,
            'first_name' => $user->first_name,
            'last_name' => $user->last_name,
            'username' => $user->username,
            'email' => $user->email,
            'role' => $user->role,
            'avatar' => $user->avatar,
            'token' => auth('api')->tokenById($user->id),
            'last_activity_at' => $user->last_activity_at,
        ];
    }

    /**
     * Log the user out and invalidate their JWT.
     *
     * When a device id is supplied, that device's Firebase push token is
     * also removed.
     *
     * @param  User|null  $user  The authenticated user, if resolvable.
     * @param  string|null  $deviceId  Device whose Firebase token to drop.
     */
    public function logout(?User $user, ?string $deviceId): void
    {
        Log::info('Logout attempt', [
            'user_id' => $user?->id,
            'device_id' => $deviceId,
        ]);

        // Drop the Firebase token so the server stops pushing to a
        // now-signed-out device.
        if ($deviceId !== null && $user) {
            $deleted = FirebaseTokens::where('user_id', $user->id)
                ->where('device_id', $deviceId)
                ->delete();

            Log::info('Token deleted', ['count' => $deleted]);
        }

        auth('api')->logout();
    }
}
