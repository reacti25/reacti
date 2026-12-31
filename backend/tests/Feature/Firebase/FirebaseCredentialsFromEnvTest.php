<?php

namespace Tests\Feature\Firebase;

use GuzzleHttp\Promise\Create;
use GuzzleHttp\Psr7\Response;
use Illuminate\Support\Facades\File;
use Kreait\Laravel\Firebase\Facades\Firebase;
use PHPUnit\Framework\Attributes\Test;
use Psr\Http\Message\RequestInterface;
use Tests\TestCase;

/**
 * Where the push (Firebase) service account comes from.
 *
 * A container on AWS has no hand-edited file on disk, so there the service
 * account arrives as JSON text in `FIREBASE_CREDENTIALS` (from Parameter
 * Store). Hostinger keeps a file path in the same variable. The installed
 * Firebase package already tells the two apart (a value starting with `{`
 * is JSON), so the app has no code of its own for this: these tests pin the
 * package behaviour both servers rely on, so an upgrade cannot change it
 * unnoticed.
 *
 * No request leaves the machine: a client middleware answers in Google's
 * place before the request is signed, which is also why the key in the fake
 * service account is a placeholder and not a key.
 */
class FirebaseCredentialsFromEnvTest extends TestCase
{
    /** The environment names the package config reads for the service account and the project. */
    private const NAMES = ['FIREBASE_CREDENTIALS', 'GOOGLE_APPLICATION_CREDENTIALS', 'FIREBASE_PROJECT'];

    /** Where the file test writes its service account, relative to the app like the Hostinger value. */
    private const CREDENTIALS_FILE = 'storage/framework/testing/firebase-credentials-test.json';

    /** Addresses of the push requests the app tried to send to Google. */
    private array $sentTo = [];

    /** The environment as it was before the test, per source, to put back afterwards. */
    private array $environmentBefore = [];

    /** Remember the environment, which these tests change. */
    protected function setUp(): void
    {
        parent::setUp();

        $this->environmentBefore = [$_SERVER, $_ENV, array_map(getenv(...), array_combine(self::NAMES, self::NAMES))];
    }

    /** Put the environment back and remove the service account file. */
    protected function tearDown(): void
    {
        [$_SERVER, $_ENV, $process] = $this->environmentBefore;
        foreach ($process as $name => $value) {
            putenv($value === false ? $name : "$name=$value");
        }
        File::delete(base_path(self::CREDENTIALS_FILE));

        parent::tearDown();
    }

    /** AWS: the service account given as JSON text is accepted, and pushes go to the project it names. */
    #[Test]
    public function a_service_account_given_as_json_text_sends_pushes_to_its_project(): void
    {
        $this->loadFirebaseConfigFrom([
            'FIREBASE_CREDENTIALS' => $this->fakeServiceAccount('reacti-fake-from-env'),
            'FIREBASE_PROJECT' => 'app',
        ]);

        Firebase::messaging()->send(['token' => 'a-device-token']);

        $this->assertSame(['https://fcm.googleapis.com/v1/projects/reacti-fake-from-env/messages:send'], $this->sentTo);
    }

    /** Hostinger: a path relative to the app is still read as a file, exactly as before. */
    #[Test]
    public function a_file_path_still_loads_the_service_account_from_that_file(): void
    {
        File::ensureDirectoryExists(dirname(base_path(self::CREDENTIALS_FILE)));
        File::put(base_path(self::CREDENTIALS_FILE), $this->fakeServiceAccount('reacti-fake-from-file'));
        $this->loadFirebaseConfigFrom(['FIREBASE_CREDENTIALS' => self::CREDENTIALS_FILE, 'FIREBASE_PROJECT' => 'app']);

        Firebase::messaging()->send(['token' => 'a-device-token']);

        $this->assertSame(['https://fcm.googleapis.com/v1/projects/reacti-fake-from-file/messages:send'], $this->sentTo);
    }

    /** With nothing set the app configures no service account and uses the project named `app`, as today. */
    #[Test]
    public function nothing_is_configured_when_the_values_are_unset(): void
    {
        $this->loadFirebaseConfigFrom([]);

        $this->assertNull(config('firebase.projects.app.credentials'));
        $this->assertSame('app', config('firebase.default'));
        $this->assertSame(['app'], array_keys(config('firebase.projects')));
    }

    /**
     * Rebuild the Firebase config the way a server boot does, from these
     * environment values only, and catch every push request it leads to.
     *
     * @param  array<string, string>  $environment  Values for {@see NAMES}; a name left out is unset.
     */
    private function loadFirebaseConfigFrom(array $environment): void
    {
        foreach (self::NAMES as $name) {
            unset($_SERVER[$name], $_ENV[$name]);
            putenv($name);
        }
        // env() looks in $_SERVER first, so one source is enough.
        $_SERVER = $environment + $_SERVER;

        config(['firebase' => require base_path('vendor/kreait/laravel-firebase/config/firebase.php')]);
        config(['firebase.projects.app.http_client_options.guzzle_middlewares' => [$this->answerInGooglesPlace(...)]]);
    }

    /**
     * Client middleware that records the request and answers it with a
     * success, without passing it on: nothing is signed and nothing is sent.
     *
     * @param  callable  $next  The rest of the client, never called.
     * @return callable The handler the Firebase client calls for each request.
     */
    private function answerInGooglesPlace(callable $next): callable
    {
        return function (RequestInterface $request): mixed {
            $this->sentTo[] = (string) $request->getUri();

            return Create::promiseFor(new Response(200, [], '{"name":"projects/fake/messages/1"}'));
        };
    }

    /**
     * A service account file's content for a project that does not exist.
     *
     * @param  string  $projectId  The project the account claims to belong to.
     * @return string The JSON text, in the shape Google's console downloads.
     */
    private function fakeServiceAccount(string $projectId): string
    {
        return json_encode([
            'type' => 'service_account',
            'project_id' => $projectId,
            'private_key' => 'placeholder-not-a-key',
            'client_email' => "push@$projectId.iam.gserviceaccount.com",
        ]);
    }
}
