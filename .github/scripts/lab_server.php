<?php

/**
 * The testing lab's router for `php artisan serve` (lab only).
 *
 * e2e_backend.sh copies this file to backend/server.php, where artisan serve
 * looks for a router of its own before using Laravel's.
 *
 * Why: PHP's built-in server ignores a request for part of a file ("Range")
 * and sends the whole file with a plain 200. The iPhone's video player asks
 * for parts and refuses a server that answers like that, so no video from
 * the lab server could play on the iPhone simulator. Production serves files
 * through nginx, which answers such requests by itself.
 *
 * This router answers a part request for a file under public/; everything
 * else goes on to Laravel's own router, unchanged.
 */
$file = getcwd().urldecode(parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH) ?? '');

if (is_file($file) && preg_match('/^bytes=(\d*)-(\d*)$/', $_SERVER['HTTP_RANGE'] ?? '', $part)) {
    $size = filesize($file);
    if ($part[1] === '') {
        // "bytes=-N": the last N bytes.
        $start = max(0, $size - (int) $part[2]);
        $end = $size - 1;
    } else {
        $start = (int) $part[1];
        $end = $part[2] === '' ? $size - 1 : min((int) $part[2], $size - 1);
    }

    if ($start > $end) {
        http_response_code(416);
        header("Content-Range: bytes */$size");

        return true;
    }

    $types = ['mp4' => 'video/mp4', 'mov' => 'video/quicktime', 'jpg' => 'image/jpeg', 'png' => 'image/png'];
    http_response_code(206);
    header('Content-Type: '.($types[strtolower(pathinfo($file, PATHINFO_EXTENSION))] ?? 'application/octet-stream'));
    header('Accept-Ranges: bytes');
    header("Content-Range: bytes $start-$end/$size");
    header('Content-Length: '.($end - $start + 1));
    echo file_get_contents($file, false, null, $start, $end - $start + 1);

    return true;
}

return require __DIR__.'/vendor/laravel/framework/src/Illuminate/Foundation/resources/server.php';
