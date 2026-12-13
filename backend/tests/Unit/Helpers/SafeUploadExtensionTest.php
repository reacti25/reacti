<?php

namespace Tests\Unit\Helpers;

use App\Helpers\Helper;
use Illuminate\Http\UploadedFile;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Pins that uploads never keep a dangerous extension the client chose.
 *
 * Uploads land in public/uploads, which the web server serves directly, so
 * the stored extension must come from an allow-list, never straight from
 * the client's file name.
 */
class SafeUploadExtensionTest extends TestCase
{
    /**
     * A real upload of $bytes under the client name $name.
     *
     * Laravel's UploadedFile::fake() reports a MIME type derived from the
     * name, so it cannot show what happens when the name lies about the
     * content. A real temp file goes through the same content sniffing as
     * a production upload.
     */
    private function upload(string $name, string $bytes): UploadedFile
    {
        $path = tempnam(sys_get_temp_dir(), 'up');
        file_put_contents($path, $bytes);

        return new UploadedFile($path, $name, null, null, true);
    }

    /** The bytes of a real 1x1 PNG. */
    private function png(): string
    {
        return base64_decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
    }

    /** An allowed client extension is kept as is, so nothing changes for normal uploads. */
    #[Test]
    public function an_allowed_client_extension_is_kept(): void
    {
        $this->assertSame('jpg', Helper::safeExtension($this->upload('photo.jpg', $this->png())));
        $this->assertSame('mov', Helper::safeExtension($this->upload('clip.MOV', 'not really a video')));
    }

    /** A real image named .php is stored with the extension its bytes show. */
    #[Test]
    public function a_php_name_on_an_image_falls_back_to_the_content_extension(): void
    {
        $this->assertSame('png', Helper::safeExtension($this->upload('shell.php', $this->png())));
    }

    /** Script content under a script name ends up as an extension the server never runs. */
    #[Test]
    public function script_content_never_gets_an_executable_extension(): void
    {
        foreach (['x.php', 'x.phtml', 'x.svg', 'x.html'] as $name) {
            $ext = Helper::safeExtension($this->upload($name, '<?php echo 1; ?><script>1</script>'));

            $this->assertNotContains($ext, ['php', 'phtml', 'phar', 'svg', 'html', 'htm', 'js'], $name);
        }
    }

    /** fileUpload() and uploadImage() both store with the safe extension and a unique name. */
    #[Test]
    public function both_upload_helpers_store_a_php_named_image_safely(): void
    {
        $folder = 'safe_ext_probe_'.uniqid();
        $dir = public_path("uploads/$folder");

        try {
            $first = Helper::fileUpload($this->upload('shell.php', $this->png()), $folder, '1700000000_same');
            $second = Helper::fileUpload($this->upload('shell.php', $this->png()), $folder, '1700000000_same');
            $image = Helper::uploadImage($this->upload('shell.php', $this->png()), $folder);

            foreach ([$first, $second, $image] as $path) {
                $this->assertStringEndsWith('.png', $path);
                $this->assertFileExists(public_path($path));
            }
            // Same name and same second must not overwrite each other.
            $this->assertNotSame($first, $second);
        } finally {
            foreach (glob("$dir/*") ?: [] as $file) {
                @unlink($file);
            }
            @rmdir($dir);
        }
    }
}
