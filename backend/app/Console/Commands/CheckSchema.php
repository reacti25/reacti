<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Schema;

/**
 * Report database columns the code writes but this database does not have.
 *
 * Production's oldest tables predate the create migrations we imported, so a
 * column can exist on staging and in every test, and be missing only there.
 * That broke Delete Account (2026-10-15) and forwarding (2026-12-23). Both
 * deploys run this after migrating, so a gap shows up in the deploy's log and
 * not on someone's phone.
 *
 * Read-only: it looks at table definitions, never at rows.
 *
 * ponytail: "the code writes" means each model's $fillable. A column that is
 * only read, or set another way, is not checked; compare with a freshly
 * migrated database if one of those is ever missing.
 *
 * Usage: php artisan schema:check
 */
class CheckSchema extends Command
{
    /** Gaps we know about and the code already lives with (table.column). */
    private const KNOWN_GAPS = [
        // Missing on production; nothing writes it (see MediaDeletionTest).
        'chats.thumbnail',
    ];

    /** @var string */
    protected $signature = 'schema:check';

    /** @var string */
    protected $description = 'List columns the models write that this database does not have.';

    /**
     * Compare every model with its table and print what is missing.
     *
     * @return int SUCCESS when nothing is missing, FAILURE otherwise.
     */
    public function handle(): int
    {
        $missing = array_diff($this->missingColumns(), self::KNOWN_GAPS);
        foreach ($missing as $column) {
            $this->error("Missing column: {$column}");
        }
        if ($missing === []) {
            $this->info('Every column the models write exists.');
        }

        return $missing === [] ? self::SUCCESS : self::FAILURE;
    }

    /**
     * Every `table.column` a model writes that its table lacks. A table that
     * does not exist at all lists each of its columns.
     *
     * @return list<string>
     */
    private function missingColumns(): array
    {
        $missing = [];
        foreach (File::files(app_path('Models')) as $file) {
            $class = 'App\\Models\\'.$file->getFilenameWithoutExtension();
            $model = new $class;
            $table = $model->getTable();
            foreach (array_diff($model->getFillable(), Schema::getColumnListing($table)) as $column) {
                $missing[] = "{$table}.{$column}";
            }
        }

        return $missing;
    }
}
