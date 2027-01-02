<?php

namespace App\Console\Commands;

use App\Helpers\Helper;
use App\Models\Chat;
use App\Models\GroupMessage;
use Illuminate\Console\Command;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * STAGING-ONLY: hard-delete chat data (1:1 messages, group messages, reaction
 * messages) and their media files older than the configured age, so the staging
 * environment doesn't keep test content forever.
 *
 * The chats with people stay: the newest message of each pair of users is not
 * deleted but emptied into a short note, so the thread is still in the chat
 * list and testers do not have to find each other again every day.
 *
 * This command is destructive, so it is guarded by TWO independent gates and
 * **no-ops unless both pass** — see config/staging.php:
 *   1. config('staging.prune_enabled') — the staging-only opt-in switch.
 *   2. the app's host must equal config('staging.prune_host') — a positive
 *      allowlist; production (reacti.io) fails this and the command aborts.
 * It is never invoked on production (the scheduled trigger only reaches the
 * staging server), but these gates make it safe even if it were.
 */
class PruneStaleStagingChat extends Command
{
    /** @var string */
    protected $signature = 'chat:prune-stale-staging';

    /** @var string */
    protected $description = 'STAGING ONLY: hard-delete chat/group messages, reactions and media older than the configured age. No-ops anywhere that is not staging.';

    /**
     * Run the prune, after confirming both staging gates pass.
     *
     * @return int Command::SUCCESS on a successful run or a safe no-op;
     *             Command::FAILURE only when the identity gate rejects the host.
     */
    public function handle(): int
    {
        // Gate 1 — explicit opt-in. Only the staging .env sets this true.
        if (! config('staging.prune_enabled')) {
            $this->info('staging.prune_enabled is off — nothing pruned.');

            return self::SUCCESS;
        }

        // Gate 2 — positive identity allowlist. Abort unless we are literally the
        // staging host. Production (reacti.io) does not match and never deletes.
        $host = parse_url((string) config('app.url'), PHP_URL_HOST);
        $expected = config('staging.prune_host');
        if ($host !== $expected) {
            $this->error("Refusing to prune: host '{$host}' is not the staging host '{$expected}'.");

            return self::FAILURE;
        }

        $hours = max(1, (int) config('staging.prune_hours'));
        $cutoff = Carbon::now()->subHours($hours);
        $this->info("Pruning chat data created before {$cutoff} ({$hours}h ago)...");

        $files = 0;
        $chats = 0;
        $groupMessages = 0;

        // --- 1:1 chats (includes reaction- and reply-type messages) ---
        // withTrashed(): also clear already soft-deleted rows; forceDelete():
        // actually remove the row (a plain delete would only soft-delete).
        $newestPerPair = $this->newestMessageIdPerPair();
        $threadsKept = 0;

        Chat::withTrashed()
            ->where('created_at', '<', $cutoff)
            ->chunkById(500, function ($rows) use (&$files, &$chats, &$threadsKept, $newestPerPair) {
                foreach ($rows as $chat) {
                    $files += Helper::deleteFiles([$chat->file, $chat->thumbnail]);

                    if (isset($newestPerPair[$chat->id])) {
                        $threadsKept += (int) $this->emptyIntoThreadMarker($chat);

                        continue;
                    }

                    $chat->forceDelete();
                    $chats++;
                }
            });

        // --- group messages + their per-user status / read rows ---
        // The FKs cascade on hard delete, but we clear children explicitly first
        // so the result doesn't depend on the DB engine enforcing FK cascade.
        GroupMessage::withTrashed()
            ->where('created_at', '<', $cutoff)
            ->chunkById(500, function ($rows) use (&$files, &$groupMessages) {
                $ids = $rows->pluck('id')->all();
                DB::table('group_message_user_statuses')->whereIn('message_id', $ids)->delete();
                DB::table('group_message_reads')->whereIn('group_message_id', $ids)->delete();
                foreach ($rows as $message) {
                    $files += Helper::deleteFiles([$message->file]);
                    $message->forceDelete();
                    $groupMessages++;
                }
            });

        $this->info("Pruned {$chats} chats, {$groupMessages} group messages, {$files} media files. Kept {$threadsKept} chat threads.");

        return self::SUCCESS;
    }

    /**
     * Ids of the newest message each pair of users still has, as a lookup set.
     *
     * A person shows in the chat list only while at least one message with
     * them exists, so this one row per pair is what keeps the thread listed.
     * Grouped by the pair, not the room: a pair can own more than one room.
     * Messages the users deleted themselves are not counted, so a deleted
     * conversation keeps nothing.
     *
     * @return array<int, true>
     */
    private function newestMessageIdPerPair(): array
    {
        $ids = Chat::query()
            ->selectRaw('MAX(id) as id')
            ->groupByRaw(
                'CASE WHEN sender_id < receiver_id THEN sender_id ELSE receiver_id END, '
                .'CASE WHEN sender_id < receiver_id THEN receiver_id ELSE sender_id END'
            )
            ->pluck('id')
            ->map(fn ($id) => (int) $id)
            ->all();

        return array_fill_keys($ids, true);
    }

    /**
     * Strip a message down to a read, content-free note so the chat with that
     * person stays in the list with nothing of the old conversation in it.
     *
     * @return bool True when the row changed; false when it was already a note,
     *              which is what makes a second run a no-op.
     */
    private function emptyIntoThreadMarker(Chat $chat): bool
    {
        $chat->forceFill([
            'text' => 'Older messages were cleared.',
            'file' => null,
            'file_type' => null,
            'thumbnail' => null,
            'message_type' => 'normal',
            // Read, open and viewed: the note must never count as unread or
            // show as sealed media waiting for a reaction.
            'status' => 'read',
            'read_at' => $chat->read_at ?? now(),
            'is_blurred' => false,
            'is_viewed' => 1,
            'one_time' => false,
            'reply_to_id' => null,
            'forwarded_from' => null,
            'edited_at' => null,
        ]);

        if (! $chat->isDirty()) {
            return false;
        }

        return $chat->saveQuietly();
    }
}
