package com.ix64.hexy.cap

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import java.io.File
import java.util.Locale

/** A chosen document becomes a private song. No storage or microphone grant.
 * The copy runs off the UI thread; only a closed, whole file is announced.
 */
internal class AudioPicker(private val activity: () -> Activity?,
                           private val emit: (String, Array<out Any>) -> Unit) {
    companion object {
        const val REQUEST = 0x4953
        const val MAX_BYTES = 20L * 1024 * 1024
    }

    private var busy = false // Only read/written on the activity thread.

    fun pick() {
        val act = activity() ?: return failed("audio picker has no activity")
        act.runOnUiThread {
            if (busy) {
                failed("audio picker already open")
            } else {
                busy = true
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = "audio/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    act.startActivityForResult(intent, REQUEST)
                } catch (e: Exception) {
                    busy = false
                    failed("audio picker unavailable: ${e.message}")
                }
            }
        }
    }

    fun result(request: Int, result: Int, data: Intent?) {
        if (request != REQUEST || !busy) return
        val act = activity()
        val uri = data?.data
        if (result != Activity.RESULT_OK || uri == null || act == null) {
            busy = false
            failed("audio pick cancelled")
            return
        }
        Thread({
            try {
                val file = copy(act, uri)
                act.runOnUiThread {
                    busy = false
                    Log.i("IxCap", "audio_picked name=${file.name} size_bytes=${file.length()}")
                    emit("audio_picked", arrayOf(file.absolutePath, file.name, file.length()))
                }
            } catch (e: Exception) {
                act.runOnUiThread {
                    busy = false
                    failed(e.message ?: "audio copy failed")
                }
            }
        }, "hexy-audio-copy").start()
    }

    private fun copy(act: Activity, uri: Uri): File {
        val resolver = act.contentResolver
        var display = ""
        var declared = -1L
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
            null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val sizeColumn = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (nameColumn >= 0 && !cursor.isNull(nameColumn)) display = cursor.getString(nameColumn)
                if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) declared = cursor.getLong(sizeColumn)
            }
        }
        val ext = display.substringAfterLast('.', "").lowercase(Locale.ROOT)
        require(ext in setOf("mp3", "ogg", "wav")) { "choose an MP3, Ogg Vorbis or WAV file" }
        require(declared <= MAX_BYTES) { "song is over 20 MB" }
        val stem = display.substringBeforeLast('.').map {
            if (it.isISOControl() || it in "\\/:*?\"<>|") '_' else it
        }.joinToString("").trim(' ', '.').take(100).ifEmpty { "song" }
        val dir = File(act.filesDir, "songs")
        check(dir.isDirectory || dir.mkdirs()) { "cannot create the songs folder" }
        val partial = File.createTempFile(".audio-", ".part", dir)
        try {
            val input = resolver.openInputStream(uri) ?: error("cannot read the chosen audio")
            var total = 0L
            input.use { source ->
                partial.outputStream().use { sink ->
                    val buffer = ByteArray(32 * 1024)
                    while (true) {
                        val count = source.read(buffer)
                        if (count < 0) break
                        total += count
                        require(total <= MAX_BYTES) { "song is over 20 MB" }
                        sink.write(buffer, 0, count)
                    }
                    sink.fd.sync()
                }
            }
            require(total > 0) { "song file is empty" }
            // Never replace a song the person already picked.
            var target = File(dir, "$stem.$ext")
            var suffix = 2
            while (target.exists()) target = File(dir, "$stem (${suffix++}).$ext")
            check(partial.renameTo(target)) { "cannot save the chosen audio" }
            return target
        } finally {
            partial.delete()
        }
    }

    private fun failed(reason: String) {
        Log.w("IxCap", "audio_pick_failed: $reason")
        emit("audio_pick_failed", arrayOf(reason))
    }
}
