package com.tatancho.trainer

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Lo único nativo de la app: la ruta de Stockfish, abrir un PGN, guardar o traer una copia, abrir un enlace y no apagar la pantalla. */
class MainActivity : FlutterActivity() {
    private var pendiente: MethodChannel.Result? = null
    private var archivo: String? = null // copia de seguridad que se guarda o se trae

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tatancho/nativo")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "rutaMotor" -> result.success("${applicationInfo.nativeLibraryDir}/libstockfish.so")
                    "abrirPgn" -> {
                        pendiente?.success(null)
                        pendiente = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                        @Suppress("DEPRECATION")
                        startActivityForResult(i, ABRIR_PGN)
                    }
                    "guardarArchivo" -> {
                        pendiente?.success(null)
                        pendiente = result
                        archivo = call.argument("ruta")
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("application/octet-stream").putExtra(Intent.EXTRA_TITLE, call.argument<String>("nombre"))
                        @Suppress("DEPRECATION")
                        startActivityForResult(i, GUARDAR)
                    }
                    "traerArchivo" -> {
                        pendiente?.success(null)
                        pendiente = result
                        archivo = call.arguments as String
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                        @Suppress("DEPRECATION")
                        startActivityForResult(i, TRAER)
                    }
                    "abrirEnlace" -> try {
                        startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(call.arguments as String)))
                        result.success(true)
                    } catch (e: android.content.ActivityNotFoundException) {
                        result.success(false)
                    }
                    "pantallaDespierta" -> {
                        val f = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(f) else window.clearFlags(f)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("API clásica: evita una dependencia extra")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in ABRIR_PGN..TRAER) return
        val r = pendiente ?: return
        pendiente = null
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) return r.success(null)
        val local = archivo
        if (requestCode != ABRIR_PGN && local != null) {
            Thread {
                val hecho = runCatching {
                    val f = java.io.File(local)
                    if (requestCode == GUARDAR) {
                        contentResolver.openOutputStream(uri, "wt")!!.use { s -> f.inputStream().use { it.copyTo(s) } }
                    } else {
                        contentResolver.openInputStream(uri)!!.use { e ->
                            f.outputStream().use { s ->
                                val b = ByteArray(1 shl 16)
                                var n = 0L
                                while (true) {
                                    val k = e.read(b)
                                    if (k < 0) break
                                    n += k
                                    check(n <= MAX_COPIA) { "El archivo es demasiado grande." }
                                    s.write(b, 0, k)
                                }
                            }
                        }
                    }
                }
                runOnUiThread { hecho.fold({ r.success(true) }, { r.error("archivo", it.message, null) }) }
            }.start()
            return
        }
        Thread {
            val texto = runCatching {
                contentResolver.openInputStream(uri)!!.use { it.readNBytes(MAX_PGN).toString(Charsets.UTF_8) }
            }
            runOnUiThread { texto.fold({ r.success(it) }, { r.error("lectura", it.message, null) }) }
        }.start()
    }

    private companion object {
        const val ABRIR_PGN = 7
        const val GUARDAR = 8
        const val TRAER = 9
        const val MAX_COPIA = 300L * 1024 * 1024
        const val MAX_PGN = 30 * 1024 * 1024
    }
}
