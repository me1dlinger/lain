package com.meidlinger.lain.widget

import android.content.SharedPreferences

/** What the Flutter side last pushed through `home_widget`. */
data class MusicWidgetState(
    val title: String?,
    val artist: String?,
    val lyric: String?,
    val coverPath: String?,
    val isPlaying: Boolean,
) {
    val hasSong: Boolean get() = !title.isNullOrBlank()
}

data class MusicWidgetAppearance(
    val theme: String,
    val backgroundStart: Int,
    val backgroundEnd: Int,
    val textPrimary: Int,
    val textSecondary: Int,
    val buttonFill: Int,
    val buttonGlyph: Int,
    val coverPlaceholder: Int,
    val showCover: Boolean,
    val showTitle: Boolean,
    val showArtist: Boolean,
    val showLyric: Boolean,
    val showControls: Boolean,
)

object MusicWidgetStore {
    private const val KEY_TITLE = "title"
    private const val KEY_ARTIST = "artist"
    private const val KEY_LYRICS = "lyrics"
    private const val KEY_LYRICS_INDEX = "lyricsIndex"
    private const val KEY_IS_PLAYING = "is_playing"
    private const val KEY_COVER_PATH = "coverPath"

    private const val KEY_WIDGET_THEME = "widgetTheme"
    private const val KEY_BG_START = "widgetBgStart"
    private const val KEY_BG_END = "widgetBgEnd"
    private const val KEY_TEXT_PRIMARY = "widgetTextPrimary"
    private const val KEY_TEXT_SECONDARY = "widgetTextSecondary"
    private const val KEY_BUTTON_FILL = "widgetButtonFill"
    private const val KEY_BUTTON_GLYPH = "widgetButtonGlyph"
    private const val KEY_COVER_PLACEHOLDER = "widgetCoverPlaceholder"
    private const val KEY_SHOW_COVER = "widgetShowCover"
    private const val KEY_SHOW_TITLE = "widgetShowTitle"
    private const val KEY_SHOW_ARTIST = "widgetShowArtist"
    private const val KEY_SHOW_LYRIC = "widgetShowLyric"
    private const val KEY_SHOW_CONTROLS = "widgetShowControls"

    private const val DEFAULT_BG_START = 0xFFFFFFFF.toInt()
    private const val DEFAULT_BG_END = 0xFFF4F3F6.toInt()
    private const val DEFAULT_TEXT_PRIMARY = 0xFF000000.toInt()
    private const val DEFAULT_TEXT_SECONDARY = 0xFF8E8E93.toInt()
    private const val DEFAULT_BUTTON_FILL = 0xFF1C1B1F.toInt()
    private const val DEFAULT_BUTTON_GLYPH = 0xFFFFFFFF.toInt()
    private const val DEFAULT_COVER_PLACEHOLDER = 0xFFF2F2F7.toInt()
    // `home_widget` joins a lyric line's translations to the original text with
    // U+001F; the widget only shows the original line.
    private const val TRANSLATION_SEPARATOR = '\u001F'

    fun read(data: SharedPreferences): MusicWidgetState = MusicWidgetState(
        title = data.getString(KEY_TITLE, null),
        artist = data.getString(KEY_ARTIST, null),
        lyric = currentLyricLine(data),
        coverPath = data.getString(KEY_COVER_PATH, null),
        isPlaying = data.getBoolean(KEY_IS_PLAYING, false),
    )

    fun readAppearance(data: SharedPreferences): MusicWidgetAppearance =
        MusicWidgetAppearance(
            theme = data.getString(KEY_WIDGET_THEME, "light") ?: "light",
            backgroundStart = data.getInt(KEY_BG_START, DEFAULT_BG_START),
            backgroundEnd = data.getInt(KEY_BG_END, DEFAULT_BG_END),
            textPrimary = data.getInt(KEY_TEXT_PRIMARY, DEFAULT_TEXT_PRIMARY),
            textSecondary = data.getInt(KEY_TEXT_SECONDARY, DEFAULT_TEXT_SECONDARY),
            buttonFill = data.getInt(KEY_BUTTON_FILL, DEFAULT_BUTTON_FILL),
            buttonGlyph = data.getInt(KEY_BUTTON_GLYPH, DEFAULT_BUTTON_GLYPH),
            coverPlaceholder = data.getInt(KEY_COVER_PLACEHOLDER, DEFAULT_COVER_PLACEHOLDER),
            showCover = data.getBoolean(KEY_SHOW_COVER, true),
            showTitle = data.getBoolean(KEY_SHOW_TITLE, true),
            showArtist = data.getBoolean(KEY_SHOW_ARTIST, true),
            showLyric = data.getBoolean(KEY_SHOW_LYRIC, true),
            showControls = data.getBoolean(KEY_SHOW_CONTROLS, true),
        )

    private fun currentLyricLine(data: SharedPreferences): String? {
        val lyrics = data.getString(KEY_LYRICS, null)
        if (lyrics.isNullOrEmpty()) return null
        val index = data.getInt(KEY_LYRICS_INDEX, -1)
        if (index < 0) return null
        val lines = lyrics.split('\n')
        if (index >= lines.size) return null
        return lines[index]
            .substringBefore(TRANSLATION_SEPARATOR)
            .trim()
            .ifEmpty { null }
    }

    /**
     * Collapses the value to one line and caps it at [max] characters, adding an
     * ellipsis when it had to be cut (the layouts also ellipsize by width).
     */
    fun ellipsize(value: String?, max: Int): String {
        val text = value?.replace('\n', ' ')?.trim().orEmpty()
        if (text.length <= max) return text
        return text.take(max).trimEnd() + '…'
    }
}