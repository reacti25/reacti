<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * WhatsApp-style emoji on a message: one per person per message.
 * message_type says which table message_id points at (single = chats,
 * group = group_messages).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('message_emojis', function (Blueprint $table) {
            $table->id();
            $table->string('message_type', 8);
            $table->unsignedBigInteger('message_id');
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('emoji', 32);
            $table->timestamps();
            $table->unique(['message_type', 'message_id', 'user_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('message_emojis');
    }
};
