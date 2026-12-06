package com.greencare.greencare

import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    companion object {
        private const val TTS_CHANNEL = "com.greencare/tts"
    }

    private data class PendingUtterance(
        val text: String,
        val locale: String,
        val rate: Float,
        val pitch: Float,
    )

    private var ttsChannel: MethodChannel? = null
    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean = false
    private var ttsInitializing: Boolean = false
    private var pendingUtterance: PendingUtterance? = null
    private var utteranceCounter: Long = 0L
    @Volatile
    private var activeUtteranceId: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_CHANNEL)
        ttsChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val locale = call.argument<String>("locale") ?: "fr-FR"
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                    val pitch = (call.argument<Double>("pitch") ?: 1.0).toFloat()
                    speakText(PendingUtterance(text, locale, rate, pitch))
                    result.success(null)
                }
                "stop" -> {
                    pendingUtterance = null
                    activeUtteranceId = null
                    tts?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speakText(utterance: PendingUtterance) {
        if (utterance.text.isBlank()) {
            notifyTtsComplete()
            return
        }
        if (ttsReady && tts != null) {
            dispatchUtterance(utterance)
            return
        }
        pendingUtterance = utterance
        if (!ttsInitializing) {
            ttsInitializing = true
            tts = TextToSpeech(applicationContext) { status ->
                ttsInitializing = false
                if (status == TextToSpeech.SUCCESS) {
                    ttsReady = true
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}

                        override fun onDone(utteranceId: String?) {
                            if (utteranceId == activeUtteranceId) {
                                activeUtteranceId = null
                                notifyTtsComplete()
                            }
                        }

                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            if (utteranceId == activeUtteranceId) {
                                activeUtteranceId = null
                                notifyTtsComplete()
                            }
                        }

                        override fun onError(utteranceId: String?, errorCode: Int) {
                            if (utteranceId == activeUtteranceId) {
                                activeUtteranceId = null
                                notifyTtsComplete()
                            }
                        }
                    })
                    val queued = pendingUtterance
                    pendingUtterance = null
                    if (queued != null) {
                        dispatchUtterance(queued)
                    }
                } else {
                    ttsReady = false
                    pendingUtterance = null
                    notifyTtsComplete()
                }
            }
        }
    }

    private fun dispatchUtterance(utterance: PendingUtterance) {
        val engine = tts ?: return
        val id = "gc_tts_${++utteranceCounter}"
        activeUtteranceId = id
        engine.language = Locale.forLanguageTag(utterance.locale)
        engine.setSpeechRate(utterance.rate)
        engine.setPitch(utterance.pitch)
        val status = engine.speak(utterance.text, TextToSpeech.QUEUE_FLUSH, null, id)
        if (status == TextToSpeech.ERROR) {
            activeUtteranceId = null
            notifyTtsComplete()
        }
    }

    private fun notifyTtsComplete() {
        runOnUiThread {
            ttsChannel?.invokeMethod("onComplete", null)
        }
    }

    override fun onDestroy() {
        pendingUtterance = null
        activeUtteranceId = null
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        super.onDestroy()
    }
}
