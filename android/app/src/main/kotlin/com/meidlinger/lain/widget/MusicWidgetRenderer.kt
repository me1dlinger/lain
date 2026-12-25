package com.meidlinger.lain.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.util.LruCache
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.meidlinger.lain.MainActivity
import com.meidlinger.lain.R
import java.io.File

/**
 * Builds the home screen widget views from the state the Flutter side pushed.
 *
 * The panel is a generated rounded gradient (following the widget theme and,
 * in pastel mode, the playing cover); icons and text follow the same palette.
 */
object MusicWidgetRenderer {
    private data class WidgetMetrics(
        val widthDp: Float,
        val heightDp: Float,
        val scale: Float,
    )
    // Hard caps on top of the layouts' `maxLines="1" + ellipsize="end"`, so a very
    // long value cannot fill the whole widget before the width limit kicks in.
    private const val MAX_TITLE = 28
    private const val MAX_ARTIST = 32
    private const val MAX_LYRIC = 48

    // Cover cache files are square; 256px covers the 72dp slot even at 3x.
    private const val COVER_BOUND = 256
    private const val COVER_RADIUS_DP = 10f

    private val coverCache = LruCache<String, Bitmap>(4)
    private val backgroundCache = LruCache<String, Bitmap>(8)
    private val placeholderCache = LruCache<Int, Bitmap>(6)

    fun update(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
        data: SharedPreferences,
        withLyrics: Boolean,
    ) {
        val state = MusicWidgetStore.read(data)
        val appearance = MusicWidgetStore.readAppearance(data, wide = withLyrics)
        for (id in ids) {
            manager.updateAppWidget(id, build(context, id, state, appearance, withLyrics))
        }
    }

    private fun build(
        context: Context,
        widgetId: Int,
        state: MusicWidgetState,
        appearance: MusicWidgetAppearance,
        withLyrics: Boolean,
    ): RemoteViews {
        val coverOnEnd = appearance.layout == "coverEnd"
        val layout = when {
            withLyrics && coverOnEnd -> R.layout.widget_player_4x2_cover_right
            withLyrics -> R.layout.widget_player_4x2
            coverOnEnd -> R.layout.widget_player_2x2_cover_right
            else -> R.layout.widget_player_2x2
        }
        val views = RemoteViews(context.packageName, layout)
        val metrics = widgetMetrics(context, widgetId, wide = withLyrics)
        val baseScale = metrics.scale
        val verticalPaddingDp = if (withLyrics) 20f else 16f
        val innerHeightDp = (metrics.heightDp - verticalPaddingDp).coerceAtLeast(40f)

        // The app preview is drawn on a 280x126 or 140x140 design surface. A
        // launcher cell is usually larger, so fixed dp values made the home
        // widget look sparse with a tiny cover. Scale the editable geometry
        // with the real widget width so both surfaces keep the same ratios.
        val coverDp = (appearance.coverSizeDp * baseScale).coerceIn(
            if (withLyrics) 32f else 24f,
            innerHeightDp,
        )
        setViewSize(views, R.id.widget_cover, coverDp, coverDp)

        val textScale = (appearance.textScalePercent / 100f) * baseScale
        val titleSize = (if (withLyrics) 14f else 12f) * textScale
        val bodySize = (if (withLyrics) 12f else 10f) * textScale
        views.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, titleSize)
        views.setTextViewTextSize(R.id.widget_artist, TypedValue.COMPLEX_UNIT_SP, bodySize)
        views.setTextViewTextSize(R.id.widget_lyric, TypedValue.COMPLEX_UNIT_SP, bodySize)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val axis = "'wght' ${appearance.fontWeight}"
            views.setString(R.id.widget_title, "setFontVariationSettings", axis)
            views.setString(R.id.widget_artist, "setFontVariationSettings", axis)
            views.setString(R.id.widget_lyric, "setFontVariationSettings", axis)
        }

        val smallButton = (if (withLyrics) 32f else 28f) * baseScale
        val toggleButton = (if (withLyrics) 38f else 36f) * baseScale
        setViewSize(views, R.id.widget_prev, smallButton, smallButton)
        setViewSize(views, R.id.widget_toggle, toggleButton, toggleButton)
        setViewSize(views, R.id.widget_next, smallButton, smallButton)
        // Keep the scaled content inside the launcher cell on very wide or
        // short placements.
        if (innerHeightDp < (if (withLyrics) 96f else 92f) * baseScale) {
            val fit = (innerHeightDp / (if (withLyrics) 96f else 92f))
            // Only the cover is clamped; text can ellipsize without clipping.
            val safeCover = (appearance.coverSizeDp * fit).coerceIn(
                if (withLyrics) 32f else 24f,
                innerHeightDp,
            )
            setViewSize(views, R.id.widget_cover, safeCover, safeCover)
        }

        // The generated rounded gradient supplies the panel colour and keeps
        // transparent corners, so it can follow the widget theme and cover.
        views.setImageViewBitmap(
            R.id.widget_bg,
            backgroundBitmap(
                appearance,
                wide = withLyrics,
                coverPath = state.coverPath,
            ),
        )

        val title = if (state.hasSong) {
            MusicWidgetStore.ellipsize(state.title, MAX_TITLE)
        } else {
            context.getString(R.string.widget_empty_title)
        }
        views.setTextViewText(R.id.widget_title, title)
        views.setTextColor(R.id.widget_title, appearance.textPrimary)
        views.setTextViewText(
            R.id.widget_artist,
            MusicWidgetStore.ellipsize(state.artist, MAX_ARTIST),
        )
        views.setTextColor(
            R.id.widget_artist,
            if (withLyrics) appearance.textPrimary else appearance.textSecondary,
        )
        views.setTextViewText(
            R.id.widget_lyric,
            MusicWidgetStore.ellipsize(state.lyric, MAX_LYRIC),
        )
        views.setTextColor(R.id.widget_lyric, appearance.textSecondary)

        val cover = coverBitmap(context, state.coverPath)
            ?: placeholderCover(appearance.coverPlaceholder)
        views.setImageViewBitmap(R.id.widget_cover, cover)
        views.setViewVisibility(
            R.id.widget_lyric,
            if (appearance.showLyric) View.VISIBLE else View.GONE,
        )

        val dark = appearance.theme == "dark"
        views.setImageViewResource(
            R.id.widget_prev,
            if (dark) R.drawable.ic_widget_skip_previous_dark else R.drawable.ic_widget_skip_previous,
        )
        views.setImageViewResource(
            R.id.widget_next,
            if (dark) R.drawable.ic_widget_skip_next_dark else R.drawable.ic_widget_skip_next,
        )
        views.setImageViewResource(
            R.id.widget_toggle,
            if (state.isPlaying) {
                if (dark) R.drawable.ic_widget_pause_filled_dark else R.drawable.ic_widget_pause_filled
            } else {
                if (dark) R.drawable.ic_widget_play_filled_dark else R.drawable.ic_widget_play_filled
            },
        )
        views.setInt(
            R.id.widget_toggle,
            "setBackgroundResource",
            if (dark) R.drawable.widget_play_button_background_dark else R.drawable.widget_play_button_background,
        )
        views.setContentDescription(
            R.id.widget_toggle,
            context.getString(
                if (state.isPlaying) R.string.widget_action_pause else R.string.widget_action_play,
            ),
        )

        views.setOnClickPendingIntent(
            R.id.widget_prev,
            action(context, widgetId, MusicWidgetActionReceiver.ACTION_PREVIOUS, 1, state.isPlaying),
        )
        views.setOnClickPendingIntent(
            R.id.widget_next,
            action(context, widgetId, MusicWidgetActionReceiver.ACTION_NEXT, 2, state.isPlaying),
        )
        views.setOnClickPendingIntent(
            R.id.widget_toggle,
            action(context, widgetId, MusicWidgetActionReceiver.ACTION_TOGGLE, 3, state.isPlaying),
        )
        views.setOnClickPendingIntent(R.id.widget_root, openApp(context, widgetId))
        return views
    }

    private fun widgetMetrics(
        context: Context,
        widgetId: Int,
        wide: Boolean,
    ): WidgetMetrics {
        val options = AppWidgetManager.getInstance(context).getAppWidgetOptions(widgetId)
        val landscape = context.resources.configuration.orientation ==
            Configuration.ORIENTATION_LANDSCAPE
        val widthDp = if (landscape) {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0)
        } else {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
        }.toFloat()
        val heightDp = if (landscape) {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
        } else {
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
        }.toFloat()
        val referenceWidth = if (wide) 280f else 140f
        val referenceHeight = if (wide) 126f else 140f
        val realWidth = if (widthDp > 0f) widthDp else referenceWidth
        val realHeight = if (heightDp > 0f) heightDp else referenceHeight
        val scale = (realWidth / referenceWidth).coerceIn(0.75f, 1.6f)
        return WidgetMetrics(realWidth, realHeight, scale)
    }

    private fun setViewSize(views: RemoteViews, id: Int, widthDp: Float, heightDp: Float) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setViewLayoutWidth(id, widthDp, TypedValue.COMPLEX_UNIT_DIP)
            views.setViewLayoutHeight(id, heightDp, TypedValue.COMPLEX_UNIT_DIP)
        }
    }

    private fun action(
        context: Context,
        widgetId: Int,
        action: String,
        slot: Int,
        isPlaying: Boolean,
    ): PendingIntent {
        val intent = Intent(context, MusicWidgetActionReceiver::class.java).apply {
            this.action = action
            putExtra(MusicWidgetActionReceiver.EXTRA_IS_PLAYING, isPlaying)
        }
        return PendingIntent.getBroadcast(
            context,
            widgetId * 10 + slot,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun openApp(context: Context, widgetId: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context,
            widgetId * 10 + 9,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun backgroundBitmap(
        appearance: MusicWidgetAppearance,
        wide: Boolean,
        coverPath: String?,
    ): Bitmap {
        val coverFile = coverPath?.let { File(it) }?.takeIf { it.isFile }
        val useCover = appearance.theme == "vivid" && coverFile != null
        val coverIdentity = if (useCover) {
            "$coverPath|${coverFile!!.length()}|${coverFile.lastModified()}"
        } else {
            "flat"
        }
        val key = "${appearance.theme}|${appearance.backgroundStart}|" +
            "${appearance.backgroundEnd}|${appearance.vividTint}|" +
            "${appearance.coverBlendPercent}|$wide|$coverIdentity"
        backgroundCache.get(key)?.let { return it }

        val width = if (wide) 560 else 280
        val height = if (wide) 260 else 280
        val radius = 50f
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val blurred = if (useCover) blurredSquare(coverFile!!) else null
        if (blurred != null) {
            val clip = Path().apply {
                addRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, Path.Direction.CW)
            }
            canvas.save()
            canvas.clipPath(clip)
            // The blurred cover is stretched over the panel, then the same
            // pastel tint used by the app is laid over it; the widget's cover
            // blend decides how much of the artwork shows through.
            canvas.drawBitmap(
                blurred,
                null,
                RectF(0f, 0f, width.toFloat(), height.toFloat()),
                Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
            )
            val blend = appearance.coverBlendPercent.coerceIn(0, 65)
            val overlayAlpha = (255 * (100 - blend) / 100).coerceIn(0, 255)
            val overlay = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = (appearance.vividTint and 0x00FFFFFF) or (overlayAlpha shl 24)
            }
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), overlay)
            canvas.restore()
            blurred.recycle()
        } else {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = LinearGradient(
                0f,
                0f,
                width.toFloat(),
                height.toFloat(),
                appearance.backgroundStart,
                appearance.backgroundEnd,
                Shader.TileMode.CLAMP,
            )
            canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, paint)
        }

        backgroundCache.put(key, bitmap)
        return bitmap
    }

    /** Small, centre-cropped, box-blurred copy of the cover used behind the
     *  pastel wash of the vivid widget theme. */
    private fun blurredSquare(file: File): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val options = BitmapFactory.Options().apply {
            inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, 128)
        }
        val source = BitmapFactory.decodeFile(file.path, options) ?: return null
        val size = 96
        val small = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(small)
        val side = minOf(source.width, source.height)
        val srcRect = android.graphics.Rect(
            (source.width - side) / 2,
            (source.height - side) / 2,
            (source.width + side) / 2,
            (source.height + side) / 2,
        )
        canvas.drawBitmap(
            source,
            srcRect,
            android.graphics.Rect(0, 0, size, size),
            Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
        )
        source.recycle()
        val pixels = IntArray(size * size)
        small.getPixels(pixels, 0, size, 0, 0, size, size)
        val temp = IntArray(size * size)
        boxBlur(pixels, temp, size, radius = 4, horizontal = true)
        boxBlur(temp, pixels, size, radius = 4, horizontal = true)
        boxBlur(pixels, temp, size, radius = 3, horizontal = false)
        boxBlur(temp, pixels, size, radius = 3, horizontal = false)
        small.setPixels(pixels, 0, size, 0, 0, size, size)
        return small
    }

    private fun boxBlur(
        source: IntArray,
        dest: IntArray,
        size: Int,
        radius: Int,
        horizontal: Boolean,
    ) {
        val span = radius * 2 + 1
        for (y in 0 until size) {
            for (x in 0 until size) {
                var a = 0
                var r = 0
                var g = 0
                var b = 0
                for (k in -radius..radius) {
                    val sx = if (horizontal) (x + k).coerceIn(0, size - 1) else x
                    val sy = if (horizontal) y else (y + k).coerceIn(0, size - 1)
                    val c = source[sy * size + sx]
                    a += (c ushr 24) and 0xFF
                    r += (c ushr 16) and 0xFF
                    g += (c ushr 8) and 0xFF
                    b += c and 0xFF
                }
                dest[y * size + x] =
                    ((a / span) shl 24) or
                        ((r / span) shl 16) or
                        ((g / span) shl 8) or
                        (b / span)
            }
        }
    }

    private fun placeholderCover(color: Int): Bitmap {
        placeholderCache.get(color)?.let { return it }

        val size = 128
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
        canvas.drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), 22f, 22f, paint)
        placeholderCache.put(color, bitmap)
        return bitmap
    }

    /** Rounded, centre-cropped cover, or null when there is nothing to show. */
    private fun coverBitmap(context: Context, path: String?): Bitmap? {
        if (path.isNullOrEmpty()) return null

        val file = File(path)
        if (!file.isFile) return null

        // The key has to include the file's identity, not just its path:
        // home_widget overwrites the *same* cover file on every track change, so a
        // path-only key would keep serving the previous track's artwork (which is
        // exactly why the cover only refreshed after restarting the app).
        val cacheKey = "$path|${file.length()}|${file.lastModified()}"
        coverCache.get(cacheKey)?.let { return it }

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        val options = BitmapFactory.Options().apply {
            inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, COVER_BOUND)
        }
        val decoded = BitmapFactory.decodeFile(path, options) ?: return null

        val radius = COVER_RADIUS_DP * context.resources.displayMetrics.density
        val rounded = rounded(decoded, radius)
        coverCache.put(cacheKey, rounded)
        return rounded
    }

    private fun sampleSize(width: Int, height: Int, bound: Int): Int {
        var sample = 1
        var w = width
        var h = height
        while (w / 2 >= bound && h / 2 >= bound) {
            w /= 2
            h /= 2
            sample *= 2
        }
        return sample
    }

    private fun rounded(source: Bitmap, radiusPx: Float): Bitmap {
        val size = minOf(source.width, source.height)
        val square = if (source.width == size && source.height == size) {
            source
        } else {
            Bitmap.createBitmap(
                source,
                (source.width - size) / 2,
                (source.height - size) / 2,
                size,
                size,
            )
        }

        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = BitmapShader(square, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
        }
        Canvas(output).drawRoundRect(
            RectF(0f, 0f, size.toFloat(), size.toFloat()),
            radiusPx,
            radiusPx,
            paint,
        )
        return output
    }
}