package com.centinela.centinela

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * La copia de seguridad en Descargas/Centinela, con MediaStore: sin ningún
 * permiso, y se queda en el móvil aunque se desinstale la app.
 *
 * Solo ve y borra las copias que ha creado esta instalación. Las de antes de
 * reinstalar no se tocan: se recuperan con el selector de ficheros.
 */
class Backup(private val ctx: Context, messenger: BinaryMessenger) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "centinela/backup").setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> {
                    val name = call.argument<String>("name")
                    val bytes = call.argument<ByteArray>("bytes")
                    val keep = call.argument<Int>("keep") ?: 7
                    if (name == null || bytes == null) {
                        result.error("backup", "Faltan datos", null)
                    } else {
                        worker.execute {
                            try {
                                save(name, bytes)
                                prune(keep)
                                main.post { result.success("Descargas/Centinela") }
                            } catch (e: Exception) {
                                main.post { result.error("backup", e.message, null) }
                            }
                        }
                    }
                }
                "restart" -> {
                    val launch = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.component
                    if (launch == null || !Vigil.screenVisible) {
                        result.success(false)
                    } else {
                        result.success(true)
                        ctx.startActivity(Intent.makeRestartActivityTask(launch))
                        main.postDelayed({ Runtime.getRuntime().exit(0) }, 300)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private val downloads = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    private val folder = Environment.DIRECTORY_DOWNLOADS + "/Centinela/"

    /** Primero se escribe entera, luego se enseña, y solo entonces se quita la de hoy. */
    private fun save(name: String, bytes: ByteArray) {
        val before = own().filter { it.second == name }.map { it.first }
        val uri = ctx.contentResolver.insert(
            downloads,
            ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, "application/json")
                put(MediaStore.Downloads.RELATIVE_PATH, folder)
                put(MediaStore.Downloads.IS_PENDING, 1)
            },
        ) ?: throw IllegalStateException("Android no deja guardar en Descargas")
        try {
            ctx.contentResolver.openOutputStream(uri, "w")?.use { it.write(bytes) }
                ?: throw IllegalStateException("No se puede escribir")
            before.forEach { ctx.contentResolver.delete(ContentUris.withAppendedId(downloads, it), null, null) }
            ctx.contentResolver.update(
                uri,
                ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, name)
                    put(MediaStore.Downloads.IS_PENDING, 0)
                },
                null,
                null,
            )
        } catch (e: Exception) {
            ctx.contentResolver.delete(uri, null, null)
            throw e
        }
    }

    /** Las copias de esta instalación, de la más nueva a la más vieja. */
    private fun own(): List<Pair<Long, String>> {
        val out = mutableListOf<Pair<Long, String>>()
        ctx.contentResolver.query(
            downloads,
            arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME),
            "${MediaStore.Downloads.RELATIVE_PATH} = ? AND ${MediaStore.Downloads.OWNER_PACKAGE_NAME} = ?" +
                " AND ${MediaStore.Downloads.DISPLAY_NAME} LIKE 'centinela-%'",
            arrayOf(folder, ctx.packageName),
            "${MediaStore.Downloads.DATE_ADDED} DESC, ${MediaStore.Downloads._ID} DESC",
        )?.use { c ->
            while (c.moveToNext()) out.add(c.getLong(0) to c.getString(1))
        }
        return out
    }

    private fun prune(keep: Int) {
        own().drop(keep).forEach { ctx.contentResolver.delete(ContentUris.withAppendedId(downloads, it.first), null, null) }
    }
}
