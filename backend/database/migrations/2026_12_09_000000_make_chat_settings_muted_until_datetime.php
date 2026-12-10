<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * chat_settings.muted_until becomes DATETIME.
 *
 * "Mute always" is stored as 2999-01-01 (ChatSettingsService). A MySQL
 * TIMESTAMP ends in January 2038, so staging refused that save and the app
 * said "Couldn't save" (Achia, staging 1241, 2026-12-09). DATETIME runs to
 * the year 9999. SQLite, which the PHP tests use, accepts either.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('chat_settings', function (Blueprint $table) {
            $table->dateTime('muted_until')->nullable()->change();
        });
    }

    public function down(): void
    {
        // A TIMESTAMP cannot hold "always": those chats go back to unmuted.
        DB::table('chat_settings')->where('muted_until', '>', '2038-01-01')->update(['muted_until' => null]);
        Schema::table('chat_settings', function (Blueprint $table) {
            $table->timestamp('muted_until')->nullable()->change();
        });
    }
};
