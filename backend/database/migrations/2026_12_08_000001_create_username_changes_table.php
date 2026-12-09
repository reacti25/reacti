<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Each @name change: limits changes to two in 14 days, and holds the old
 * name for 14 days so nobody can take it to pretend to be its owner.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('username_changes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('old_username');
            $table->timestamps();
            $table->index(['old_username', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('username_changes');
    }
};
