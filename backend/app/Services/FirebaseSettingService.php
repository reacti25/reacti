<?php

namespace App\Services;

use App\Http\Controllers\Web\Backend\Settings\FirebaseController;
use Illuminate\Support\Facades\File;

/**
 * Business logic for the Firebase-credentials admin settings screen.
 *
 * Extracted from {@see FirebaseController} so the controller only validates
 * input and shapes the view/redirect responses. The value is a path to the
 * service-account file; the controller only accepts path characters, so the
 * `.env` line cannot carry anything else.
 */
class FirebaseSettingService
{
    /**
     * Read the current Firebase credentials path from the loaded config.
     *
     * Read through config (not env()) because deploys cache the config, after
     * which env() outside config files returns null.
     *
     * @return array ['firebase_credentials' => string] for the settings view.
     */
    public function currentSettings(): array
    {
        return [
            'firebase_credentials' => (string) config('firebase.projects.app.credentials', ''),
        ];
    }

    /**
     * Set the `FIREBASE_CREDENTIALS` line in the project's `.env`.
     *
     * Replaces only that whole line (appending it when missing) and leaves
     * every other line as it was. Takes effect after the next config cache
     * rebuild (the next deploy).
     *
     * @param  string|null  $firebaseCredentials  Path to the credentials file.
     */
    public function update(?string $firebaseCredentials): void
    {
        $path = base_path('.env');
        $line = 'FIREBASE_CREDENTIALS='.$firebaseCredentials;
        $env = File::get($path);

        // A callback, so the value is never read as a regex replacement.
        $updated = preg_replace_callback('/^FIREBASE_CREDENTIALS=.*$/m', fn () => $line, $env, 1, $count);
        if ($count === 0) {
            $updated = rtrim($env, "\n")."\n".$line."\n";
        }

        File::put($path, $updated);
    }
}
