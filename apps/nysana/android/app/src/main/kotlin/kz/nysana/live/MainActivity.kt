package kz.nysana.live

import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private var tone: ToneGenerator? = null

    // The end timer (T25, end_timer_signals_io.dart): beeps and a screen
    // that stays on while it runs. No plugin: ToneGenerator and a window flag.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "kz.nysana.live/end_timer",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "beeps" -> {
                    val pattern = (call.arguments as? List<*>)
                        ?.mapNotNull { (it as? Number)?.toInt() }
                        .orEmpty()
                    beeps(pattern)
                    result.success(null)
                }
                "keepScreenOn" -> {
                    if (call.arguments == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Beeps by on/off lengths in ms (on, off, on, …), on the media volume.
    private fun beeps(pattern: List<Int>) {
        val gen = tone ?: try {
            ToneGenerator(AudioManager.STREAM_MUSIC, ToneGenerator.MAX_VOLUME)
        } catch (e: RuntimeException) {
            null
        }?.also { tone = it } ?: return
        var at = 0L
        pattern.forEachIndexed { i, ms ->
            if (i % 2 == 0) {
                handler.postDelayed(
                    { gen.startTone(ToneGenerator.TONE_DTMF_A, ms) },
                    at,
                )
            }
            at += ms
        }
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        tone?.release()
        tone = null
        super.onDestroy()
    }
}
