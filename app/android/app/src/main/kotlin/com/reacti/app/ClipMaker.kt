package com.reacti.app

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextureOverlay
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Makes the shared clip: one tall video with a media and the reaction to it,
 * side by side, in step (lib/helpers/clip_maker.dart). The Android twin of
 * ios/Runner/ClipMaker.swift.
 *
 * The recipe (where each half sits, which part of each file plays) comes from
 * Dart (lib/features/chat/logic/clip_recipe.dart), so this file decides
 * nothing about looks or timing. Google's Media3 Transformer reads both files
 * straight from their addresses, draws the two side by side and writes an
 * H.264 and AAC mp4. The reaction's sound is kept; the media's own sound is
 * left out, because the reaction's microphone already recorded it.
 *
 * Everything here runs on the main thread, where the channel's calls arrive
 * and where Transformer wants to be used; Transformer does the heavy work on
 * its own threads.
 */
@OptIn(UnstableApi::class)
class ClipMaker(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "reacti/clip_maker")
    private val main = Handler(Looper.getMainLooper())

    /** The clip being made, if any; "cancel" stops it. */
    private var job: Job? = null

    /** A save waiting for the person's answer to the storage question. */
    private var waitingSave: Pair<String, MethodChannel.Result>? = null

    /** Tells Dart how far the clip is, five times a second, while one is made. */
    private val reportProgress = object : Runnable {
        override fun run() {
            val running = job ?: return
            val holder = ProgressHolder()
            if (running.transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                channel.invokeMethod("progress", holder.progress / 100.0)
            }
            main.postDelayed(this, 200)
        }
    }

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "make" -> {
                val recipe = Recipe.from(call.arguments)
                if (recipe == null) result.error("failed", "bad recipe", null) else make(recipe, result)
            }
            "cancel" -> {
                cancel()
                result.success(null)
            }
            "saveToPhotos" -> save(call.arguments as? String, result)
            else -> result.notImplemented()
        }
    }

    /**
     * Makes the clip of [recipe] and answers [result] with its path. A clip
     * made before is kept in the cache folder under the recipe's key and
     * answered at once. Errors carry the reason Dart counts: `download`,
     * `read`, `write` or `cancelled`.
     */
    private fun make(recipe: Recipe, result: MethodChannel.Result) {
        cancel()
        val folder = File(activity.cacheDir, "clips").apply { mkdirs() }
        val finished = File(folder, "${recipe.key}.mp4")
        if (finished.exists()) return result.success(finished.path)
        // Written under another name, so a half-made file is never taken for
        // a kept clip; one left by a killed app is overwritten here.
        val draft = File(folder, "${recipe.key}.part")
        draft.delete()

        val transformer = Transformer.Builder(activity.applicationContext)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    job = null
                    if (draft.renameTo(finished)) {
                        result.success(finished.path)
                    } else {
                        result.error("write", "could not keep the clip", null)
                    }
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    job = null
                    draft.delete()
                    result.error(reason(exportException), "$exportException", null)
                }
            })
            .build()
        job = Job(transformer, draft, result)
        try {
            transformer.start(composition(recipe), draft.path)
        } catch (error: RuntimeException) {
            // A recipe Transformer refuses outright (it checks its input
            // before it starts): a failure like any other, not a crash.
            job = null
            return result.error("failed", "$error", null)
        }
        main.postDelayed(reportProgress, 200)
    }

    /** Stops the clip being made; its "make" is answered `cancelled`. */
    private fun cancel() {
        val running = job ?: return
        job = null
        running.transformer.cancel()
        running.draft.delete()
        running.result.error("cancelled", null, null)
    }

    /**
     * The two files as Transformer plays them: the reaction first (it sets
     * the clip's frames, length and sound), the media second, each already
     * the size of its place in the picture, and the mark drawn over both.
     */
    private fun composition(recipe: Recipe): Composition {
        val reaction = EditedMediaItem.Builder(
            MediaItem.Builder()
                .setUri(recipe.reactionUrl)
                .setClippingConfiguration(clip(recipe.reactionStartMs, recipe.lengthMs))
                .build(),
        ).setEffects(fill(recipe.reaction)).build()

        val file = MediaItem.Builder().setUri(recipe.mediaUrl)
        val mediaBuilder = if (recipe.mediaIsVideo) {
            // A video shorter than the clip ends early; the last picture it
            // gave stays on screen until the reaction ends.
            EditedMediaItem.Builder(
                file.setClippingConfiguration(clip(recipe.mediaStartMs, recipe.lengthMs)).build(),
            ).setRemoveAudio(true)
        } else {
            // A photo has no length or frame rate of its own. Transformer
            // tells a photo by the ending of its address (.jpg, .png, ...),
            // which the server's file names always have.
            EditedMediaItem.Builder(file.setImageDurationMs(recipe.lengthMs).build())
                .setFrameRate(30)
        }
        val media = mediaBuilder.setEffects(fill(recipe.media)).build()

        val overlays: List<TextureOverlay> = listOf(mark(recipe))
        val drawnOverAll: List<Effect> = listOf(OverlayEffect(overlays))
        return Composition.Builder(
            EditedMediaItemSequence.withAudioAndVideoFrom(listOf(reaction)),
            EditedMediaItemSequence.withVideoFrom(listOf(media)),
        )
            .setVideoCompositorSettings(Layout(recipe))
            .setEffects(Effects(emptyList<AudioProcessor>(), drawnOverAll))
            .build()
    }

    /** The part of a file from [startMs] on, [lengthMs] long (less if the file ends first). */
    private fun clip(startMs: Long, lengthMs: Long): MediaItem.ClippingConfiguration =
        MediaItem.ClippingConfiguration.Builder()
            .setStartPositionMs(startMs)
            .setEndPositionMs(startMs + lengthMs)
            .build()

    /**
     * Scales a file's picture to fill [rect] and cuts what sticks out, as the
     * screen's halves do. The picture leaves this exactly [rect]'s size.
     */
    private fun fill(rect: Rect): Effects {
        val effects: List<Effect> = listOf(
            Presentation.createForWidthAndHeight(
                rect.width(),
                rect.height(),
                Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP,
            ),
        )
        return Effects(emptyList<AudioProcessor>(), effects)
    }

    /** The mark's text, drawn in the middle of its band. */
    private fun mark(recipe: Recipe): BitmapOverlay {
        val band = recipe.mark
        val bitmap = Bitmap.createBitmap(band.width(), band.height(), Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = band.height() * 0.45f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        // drawText's y is the text's baseline: lift it so the letters' middle
        // sits on the band's middle.
        val baseline = band.height() / 2f - (paint.ascent() + paint.descent()) / 2f
        Canvas(bitmap).drawText(recipe.markText, band.width() / 2f, baseline, paint)
        return BitmapOverlay.createStaticBitmapOverlay(bitmap, recipe.placeOn(band))
    }

    /** The error code Dart gets for a failed export. */
    private fun reason(error: ExportException): String = when (error.errorCode / 1000) {
        2 -> "download" // the file could not be fetched
        3 -> "read" // the phone could not decode it
        else -> "write"
    }

    /**
     * Adds the video at [path] to the phone's gallery and answers [result]
     * with whether it was saved. Android 10 and newer need no permission to
     * add a file; older phones are asked once for storage.
     */
    private fun save(path: String?, result: MethodChannel.Result) {
        if (path == null) return result.success(false)
        val storage = Manifest.permission.WRITE_EXTERNAL_STORAGE
        val mustAsk = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(activity, storage) != PackageManager.PERMISSION_GRANTED
        if (!mustAsk) return result.success(addToGallery(File(path)))
        waitingSave?.second?.success(false)
        waitingSave = path to result
        ActivityCompat.requestPermissions(activity, arrayOf(storage), SAVE_REQUEST)
    }

    /**
     * The person's answer to a permission question, forwarded by
     * [MainActivity]. Finishes the waiting save when the question was ours.
     */
    fun onPermissionAnswer(requestCode: Int, grantResults: IntArray) {
        if (requestCode != SAVE_REQUEST) return
        val (path, result) = waitingSave ?: return
        waitingSave = null
        val allowed = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        result.success(allowed && addToGallery(File(path)))
    }

    /**
     * Copies [file] into the gallery's Movies/Reacti folder; false when the
     * phone refused.
     *
     * ponytail: copied on the main thread; a clip is a few MB. Move it off
     * if a save ever stutters.
     */
    private fun addToGallery(file: File): Boolean {
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        val resolver = activity.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "reacti-${System.currentTimeMillis()}.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            if (modern) {
                put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/Reacti")
                // Hidden from other apps until the whole file is written.
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
        }
        return try {
            val entry = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: return false
            val out = resolver.openOutputStream(entry) ?: return false
            out.use { target -> file.inputStream().use { it.copyTo(target) } }
            if (modern) {
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                resolver.update(entry, values, null, null)
            }
            true
        } catch (error: Exception) {
            false
        }
    }

    /** One clip being made: its Transformer, its unfinished file, and who waits for it. */
    private class Job(
        val transformer: Transformer,
        val draft: File,
        val result: MethodChannel.Result,
    )

    /**
     * Where Transformer draws each file in the clip's picture. Input 0 is the
     * reaction and input 1 the media, in the order [composition] lists them.
     * Transformer always takes its frame times from input 0 (it sets up the
     * first listed file first), so the clip runs on the reaction's clock.
     */
    private class Layout(private val recipe: Recipe) : VideoCompositorSettings {
        override fun getOutputSize(inputSizes: List<Size>): Size = Size(recipe.width, recipe.height)

        override fun getOverlaySettings(inputId: Int, presentationTimeUs: Long): OverlaySettings =
            recipe.placeOn(if (inputId == 0) recipe.reaction else recipe.media)
    }

    /** The recipe sent by Dart (ClipRecipe.toMap plus the two files and a key). */
    private class Recipe(
        /** Names the finished file; letters, digits and dashes only. */
        val key: String,
        val mediaUrl: String,
        val reactionUrl: String,
        val mediaIsVideo: Boolean,
        /** The clip's picture, in pixels. */
        val width: Int,
        val height: Int,
        /** Where each part sits, counted from the top-left corner. */
        val media: Rect,
        val reaction: Rect,
        val mark: Rect,
        val markText: String,
        /** Where each file starts playing, and how long the clip is. */
        val reactionStartMs: Long,
        val mediaStartMs: Long,
        val lengthMs: Long,
    ) {
        /**
         * Settings that put a picture already [rect]'s size onto [rect].
         * Transformer counts places from the picture's middle, -1 to 1, with
         * up as plus.
         */
        fun placeOn(rect: Rect): StaticOverlaySettings = StaticOverlaySettings.Builder()
            .setBackgroundFrameAnchor(
                2f * rect.exactCenterX() / width - 1f,
                1f - 2f * rect.exactCenterY() / height,
            )
            .build()

        companion object {
            /** The recipe in [arguments], or null when a part is missing or wrong. */
            fun from(arguments: Any?): Recipe? {
                val map = arguments as? Map<*, *> ?: return null
                fun whole(name: String): Long? = (map[name] as? Number)?.toLong()
                val key = map["key"] as? String ?: return null
                if (key.isEmpty() || !key.all { it.isLetterOrDigit() || it == '-' }) return null
                val lengthMs = whole("lengthMs")?.takeIf { it > 0 } ?: return null
                return Recipe(
                    key = key,
                    mediaUrl = map["mediaUrl"] as? String ?: return null,
                    reactionUrl = map["reactionUrl"] as? String ?: return null,
                    mediaIsVideo = map["mediaIsVideo"] as? Boolean ?: return null,
                    width = whole("width")?.toInt() ?: return null,
                    height = whole("height")?.toInt() ?: return null,
                    media = rect(map["media"]) ?: return null,
                    reaction = rect(map["reaction"]) ?: return null,
                    mark = rect(map["mark"]) ?: return null,
                    markText = map["markText"] as? String ?: return null,
                    reactionStartMs = whole("reactionStartMs") ?: return null,
                    mediaStartMs = whole("mediaStartMs") ?: return null,
                    lengthMs = lengthMs,
                )
            }

            /** A rect from `[left, top, width, height]`; null unless it has a size. */
            private fun rect(value: Any?): Rect? {
                val numbers = (value as? List<*>)?.map { (it as? Number)?.toInt() ?: return null }
                if (numbers == null || numbers.size != 4) return null
                val (left, top, width, height) = numbers
                if (width <= 0 || height <= 0) return null
                return Rect(left, top, left + width, top + height)
            }
        }
    }

    private companion object {
        /** Marks the storage question as ours among the app's permission answers. */
        const val SAVE_REQUEST = 7411
    }
}
