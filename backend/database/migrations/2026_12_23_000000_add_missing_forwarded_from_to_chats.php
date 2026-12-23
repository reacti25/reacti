<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Give production's `chats` table the `forwarded_from` column it never had.
 *
 * Production's table is older than the create migration we imported, which
 * lists the column. So every fresh database (staging, tests) has it, and on
 * production alone forwarding to a 1:1 chat failed with "Unknown column
 * 'forwarded_from'" (2026-12-23). Where the column exists, this does nothing.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasColumn('chats', 'forwarded_from')) {
            return;
        }

        Schema::table('chats', function (Blueprint $table) {
            $table->foreignId('forwarded_from')->nullable()->constrained('users')->nullOnDelete();
        });
    }

    /**
     * Nothing to undo: on most databases the column belongs to the create
     * migration, and dropping it would lose who wrote forwarded messages.
     */
    public function down(): void {}
};
