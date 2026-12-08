<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * "Online" and "last seen", as WhatsApp shows them, with its two privacy
 * choices. Additive: older apps never read these columns.
 *
 * - online_until: the app heartbeats while open; online while this is ahead
 *   of now, so a killed app drops off by itself.
 * - last_seen_privacy: friends | nobody. Reciprocal, like WhatsApp: hiding
 *   yours hides everyone else's from you.
 * - online_privacy: friends | same (same as last seen).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('online_until')->nullable();
            $table->string('last_seen_privacy', 16)->default('friends');
            $table->string('online_privacy', 16)->default('friends');
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['online_until', 'last_seen_privacy', 'online_privacy']);
        });
    }
};
