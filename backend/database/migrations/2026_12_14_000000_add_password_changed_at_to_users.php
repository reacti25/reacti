<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Records when a user last changed or reset their password.
 *
 * Login tokens issued before this moment stop working (see
 * RejectTokensFromBeforePasswordChange), so a new password signs out the
 * account's other devices. Nullable: users who never changed it are unaffected.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasColumn('users', 'password_changed_at')) {
            return;
        }
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('password_changed_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('password_changed_at');
        });
    }
};
