<?php

/**
 * Adds users.apple_refresh_token: what Apple needs from us to cancel
 * "Sign in with Apple" when the person deletes their account
 * (AppleLinkService). Text, because it is stored encrypted. Nullable: only
 * people who sign in with Apple have one.
 */

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Adds the column; safe to run twice. */
    public function up(): void
    {
        if (Schema::hasColumn('users', 'apple_refresh_token')) {
            return;
        }

        Schema::table('users', function (Blueprint $table) {
            $table->text('apple_refresh_token')->nullable();
        });
    }

    /** Drops the column. */
    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('apple_refresh_token');
        });
    }
};
