package app.periscope.periscope

import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.File

/**
 * Get Help's files on the device: what the helper sent put in Downloads
 * (where the person looks for it), opened with whatever app takes it, and
 * files the person picks copied into the session's Shared folder for the
 * helper to fetch.
 */
object HelpFiles {
    private const val TAG = "PeriscopeHelp"

    private fun mime(name: String): String =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"

    /** [path] copied into Downloads: its address there and its name, or
     *  null if it couldn't be. Android 10 and later: the shared Downloads
     *  (no permission needed for the app's own files); before: Periscope's
     *  own Downloads folder, which file managers show. */
    fun saveToDownloads(context: Context, path: String): Map<String, String>? {
        val from = File(path)
        if (!from.isFile) return null
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, from.name)
                    put(MediaStore.Downloads.MIME_TYPE, mime(from.name))
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = context.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: return null
                resolver.openOutputStream(uri)?.use { out -> from.inputStream().use { it.copyTo(out) } }
                resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
                // Downloads may have named it otherwise (a name already taken).
                val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                } ?: from.name
                mapOf("uri" to uri.toString(), "name" to name)
            } else {
                val dir = context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: return null
                dir.mkdirs()
                val to = unique(dir, from.name)
                from.copyTo(to)
                val uri = FileProvider.getUriForFile(context, "${context.packageName}.updates", to)
                mapOf("uri" to uri.toString(), "name" to to.name)
            }
        } catch (e: Exception) {
            Log.w(TAG, "couldn't put ${from.name} in Downloads: $e")
            null
        }
    }

    /** Opens [uri] with an app that takes it; whether one did. */
    fun open(context: Context, uri: String, name: String): Boolean {
        val u = Uri.parse(uri)
        val type = context.contentResolver.getType(u) ?: mime(name)
        return try {
            context.startActivity(
                Intent(Intent.ACTION_VIEW).setDataAndType(u, type)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /** The files the person picked ([uris]) copied into [dest]: their names
     *  there. */
    fun copyInto(context: Context, uris: List<Uri>, dest: File): List<String> {
        dest.mkdirs()
        val names = mutableListOf<String>()
        for (uri in uris) {
            try {
                val name = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) it.getString(0) else null
                } ?: uri.lastPathSegment ?: "file"
                // Only a name: nothing from the picker reaches outside dest.
                val to = unique(dest, File(name).name.ifEmpty { "file" })
                context.contentResolver.openInputStream(uri)?.use { input -> to.outputStream().use { input.copyTo(it) } }
                    ?: continue
                names.add(to.name)
            } catch (e: Exception) {
                Log.w(TAG, "couldn't share a picked file: $e")
            }
        }
        return names
    }

    /** [name] in [dir], or "name (2).ext" and so on when it's taken. */
    private fun unique(dir: File, name: String): File {
        var f = File(dir, name)
        if (!f.exists()) return f
        val base = name.substringBeforeLast('.', name)
        val ext = if (name.contains('.')) "." + name.substringAfterLast('.') else ""
        var n = 2
        while (f.exists()) f = File(dir, "$base ($n)$ext").also { n++ }
        return f
    }
}
