<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * WhatsApp's per-chat and notification settings. Additive only.
 *
 * - chat_settings: one row per (user, chat) the user changed: muted until
 *   when (8 hours, 1 week, or "always" as a far date) and "mark as unread".
 *   chat_type is `single` (chat_id = the friend's user id) or `group`.
 * - users.notification_prefs: the Notifications page switches; null means
 *   every switch on.
 * - users.delivered_up_to: when this user's app last fetched its chat list;
 *   a group message is "delivered" to a member once this passes it.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('chat_settings', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('chat_type', 8);
            $table->unsignedBigInteger('chat_id');
            $table->timestamp('muted_until')->nullable();
            $table->boolean('marked_unread')->default(false);
            $table->timestamps();
            $table->unique(['user_id', 'chat_type', 'chat_id']);
        });

        Schema::table('users', function (Blueprint $table) {
            $table->json('notification_prefs')->nullable();
            $table->timestamp('delivered_up_to')->nullable();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('chat_settings');
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['notification_prefs', 'delivered_up_to']);
        });
    }
};
