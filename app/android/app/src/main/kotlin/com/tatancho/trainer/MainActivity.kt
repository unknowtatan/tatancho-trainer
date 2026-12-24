package com.tatancho.trainer

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Lo único nativo de la app: la ruta de Stockfish, abrir un PGN, abrir un enlace y no apagar la pantalla. */
class MainActivity : FlutterActivity() {
    private var pendiente: MethodChannel.Result? = null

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
        if (requestCode != ABRIR_PGN) return
        val r = pendiente ?: return
        pendiente = null
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) return r.success(null)
        Thread {
            val texto = runCatching {
                contentResolver.openInputStream(uri)!!.use { it.readNBytes(MAX_PGN).toString(Charsets.UTF_8) }
            }
            runOnUiThread { texto.fold({ r.success(it) }, { r.error("lectura", it.message, null) }) }
        }.start()
    }

    private companion object {
        const val ABRIR_PGN = 7
        const val MAX_PGN = 30 * 1024 * 1024
    }
}
