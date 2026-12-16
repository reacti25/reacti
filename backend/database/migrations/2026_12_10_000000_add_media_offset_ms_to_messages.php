<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Where the media was when a reaction's recording began ("watch together").
 *
 * `media_offset_ms` on a reaction row is the position in the original photo
 * or video, in milliseconds, at the first frame of the reaction clip. A
 * negative value means the camera started that long before the media was on
 * screen. Null on every other message, and on reactions recorded by an app
 * that does not measure it; those are played as "started together".
 *
 * Added only if missing, like the one-time columns: a half-run deploy must
 * not break the next one.
 */
return new class extends Migration
{
    /** Tables that hold reaction rows. */
    private const TABLES = ['chats', 'group_messages'];

    public function up(): void
    {
        foreach (self::TABLES as $table) {
            if (! Schema::hasColumn($table, 'media_offset_ms')) {
                Schema::table($table, fn (Blueprint $t) => $t->integer('media_offset_ms')->nullable());
            }
        }
    }

    public function down(): void
    {
        foreach (self::TABLES as $table) {
            if (Schema::hasColumn($table, 'media_offset_ms')) {
                Schema::table($table, fn (Blueprint $t) => $t->dropColumn('media_offset_ms'));
            }
        }
    }
};
