<?php

/**
 * Adds users.signup_device_id: the id of the phone an account was created
 * on, so sign-up can limit how many accounts one phone opens
 * (AuthService::ensureDeviceMaySignUp). Nullable: accounts made before this,
 * or by an app build that sends no id, have none.
 */

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Adds the column and its index; safe to run twice. */
    public function up(): void
    {
        if (Schema::hasColumn('users', 'signup_device_id')) {
            return;
        }

        Schema::table('users', function (Blueprint $table) {
            $table->string('signup_device_id', 100)->nullable()->index();
        });
    }

    /** Drops the index and the column. */
    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropIndex(['signup_device_id']);
            $table->dropColumn('signup_device_id');
        });
    }
};
