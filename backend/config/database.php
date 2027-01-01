<?php

/**
 * Database settings this project changes; everything else is the framework's.
 *
 * Laravel lays this file over its own `config/database.php`, connection by
 * connection, so only `mysql` is listed: the default connection, the other
 * connections, Redis and the migrations table stay the framework's.
 */

return [

    'connections' => [

        /*
        |----------------------------------------------------------------------
        | MySQL
        |----------------------------------------------------------------------
        |
        | The framework's own `mysql` entry, copied as it is, plus two
        | switches for a server whose database is a network trip away (the
        | AWS server reaches the Hostinger database over an encrypted link,
        | about 7 ms per trip):
        |
        | DB_EMULATE_PREPARES=true  PHP fills the values into the query
        |                           itself, so a query costs one trip
        |                           instead of two (prepare, then execute).
        | DB_PERSISTENT=true        a PHP worker keeps its database
        |                           connection open between requests, so a
        |                           request does not pay the sign-in to the
        |                           database again.
        |
        | Both are off unless set, and an option that is off is left out of
        | the list, so a server with the database beside it (Hostinger) gets
        | exactly the framework's settings.
        |
        | filter_var() is there because PDO reads these two loosely: any text
        | in the persistent option, even "false", switches it on.
        |
        */

        'mysql' => [
            'driver' => 'mysql',
            'url' => env('DB_URL'),
            'host' => env('DB_HOST', '127.0.0.1'),
            'port' => env('DB_PORT', '3306'),
            'database' => env('DB_DATABASE', 'laravel'),
            'username' => env('DB_USERNAME', 'root'),
            'password' => env('DB_PASSWORD', ''),
            'unix_socket' => env('DB_SOCKET', ''),
            'charset' => env('DB_CHARSET', 'utf8mb4'),
            'collation' => env('DB_COLLATION', 'utf8mb4_unicode_ci'),
            'prefix' => '',
            'prefix_indexes' => true,
            'strict' => true,
            'engine' => null,
            'options' => array_filter([
                PDO::ATTR_EMULATE_PREPARES => filter_var(env('DB_EMULATE_PREPARES', false), FILTER_VALIDATE_BOOLEAN),
                PDO::ATTR_PERSISTENT => filter_var(env('DB_PERSISTENT', false), FILTER_VALIDATE_BOOLEAN),
            ]) + (extension_loaded('pdo_mysql') ? array_filter([
                PDO::MYSQL_ATTR_SSL_CA => env('MYSQL_ATTR_SSL_CA'),
            ]) : []),
        ],

    ],

];
