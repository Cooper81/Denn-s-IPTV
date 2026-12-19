package io.github.cooper81.denns_iptv

import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val folder by lazy { DeviceFolder(this) }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (folder.onResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Der vom Nutzer gewählte Ordner auf dem Gerät.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "denns/saf")
            .setMethodCallHandler(folder::call)
        // Ein Bild aus einem Video holen, für die Aufnahmen.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "denns/frame")
            .setMethodCallHandler { call, result ->
                val video = call.argument<String>("video")
                val at = call.argument<Number>("atMicros")?.toLong() ?: 0L
                if (call.method != "grab" || video == null) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                worker.execute {
                    val image = grab(video, at)
                    main.post { result.success(image) }
                }
            }
    }

    /** Das Bild als JPEG, höchstens 640 Punkte breit, oder null. */
    private fun grab(video: String, atMicros: Long): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            if (video.startsWith("http")) {
                retriever.setDataSource(video, HashMap<String, String>())
            } else {
                retriever.setDataSource(video)
            }
            // Kurze Aufnahmen haben an der gewünschten Stelle nichts mehr.
            val frame = retriever.getFrameAtTime(
                atMicros,
                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: retriever.frameAtTime ?: return null
            val width = minOf(640, frame.width)
            val height = frame.height * width / frame.width
            val small = Bitmap.createScaledBitmap(frame, width, height, true)
            val out = ByteArrayOutputStream()
            small.compress(Bitmap.CompressFormat.JPEG, 85, out)
            Log.i("DennsFrame", "Bild ${width}x$height, ${out.size()} Byte")
            out.toByteArray()
        } catch (error: Exception) {
            // Ohne Adresse: Sie kann Zugangsdaten enthalten.
            Log.w("DennsFrame", "Kein Bild: ${error.javaClass.simpleName}")
            null
        } finally {
            retriever.release()
        }
    }
}
