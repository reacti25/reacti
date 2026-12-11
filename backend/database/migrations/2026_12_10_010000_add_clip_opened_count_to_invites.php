<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Counts invite pages opened from a shared clip.
 *
 * A clip of a media beside its reaction goes out to other apps with the
 * sharer's invite link, tagged `?s=clip`. This counter says how many of an
 * invite's opens started from such a clip, so the clip's pull can be told
 * apart from a plain invite. Same reasoning as the other funnel counters: a
 * number on a row we already own, no script and no cookie on a public page.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasColumn('invites', 'clip_opened_count')) {
            return;
        }
        Schema::table('invites', function (Blueprint $table) {
            $table->unsignedInteger('clip_opened_count')->default(0)->after('opened_count');
        });
    }

    public function down(): void
    {
        Schema::table('invites', function (Blueprint $table) {
            $table->dropColumn('clip_opened_count');
        });
    }
};
