<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Puts the December 2026 privacy policy on the privacy page (web and app).
 *
 * The text goes live with the server deploy that makes it true, so nobody has
 * to paste it into the admin dashboard of each server. It can still be edited
 * there afterwards. Text: `database/content/privacy-policy-2026-12.md`.
 */
return new class extends Migration
{
    /**
     * Replace the text of the privacy page, or add the page on a server that
     * has none (staging had none, so its privacy page was empty).
     */
    public function up(): void
    {
        $markdown = file_get_contents(database_path('content/privacy-policy-2026-12.md'));

        DB::table('dynamic_pages')->updateOrInsert(['page_slug' => 'privacy-policy'], [
            'page_title' => 'Privacy Policy',
            'page_content' => (string) Str::markdown($markdown),
            'updated_at' => now(),
        ]);
    }

    /**
     * Nothing to undo: the previous text is in
     * `docs/legal/PRIVACY-POLICY-DRAFT.md`, and a rollback of the server must
     * not silently bring an outdated policy back.
     */
    public function down(): void {}
};
