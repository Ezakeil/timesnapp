package com.example.anti_fraud_timestamp_camera

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity: FlutterActivity() {
    private val VIDEO_CHANNEL = "anti_fraud_timestamp/native_video"
    private val IMAGE_CHANNEL = "anti_fraud_timestamp/image_processor"

    private val bgThread = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        // ── Native video recorder channel ────────────────────────────────────
        MethodChannel(messenger, VIDEO_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startRecording" -> {
                    val args = call.arguments as? Map<String, Any>
                    result.success(NativeVideoRecorder.startRecording(args ?: emptyMap()))
                }
                "pushCameraFrame" -> {
                    val bytes = (call.arguments as? Map<String, Any>)?.get("bytes") as? ByteArray
                    if (bytes != null) result.success(NativeVideoRecorder.pushCameraFrame(bytes))
                    else result.error("NO_BYTES", "", null)
                }
                "pushOverlayFrame" -> {
                    val bytes = (call.arguments as? Map<String, Any>)?.get("bytes") as? ByteArray
                    if (bytes != null) result.success(NativeVideoRecorder.pushOverlayFrame(bytes))
                    else result.error("NO_BYTES", "", null)
                }
                "stopRecording" -> result.success(NativeVideoRecorder.stopRecording())
                else -> result.notImplemented()
            }
        }

        // ── Native image processor channel ───────────────────────────────────
        MethodChannel(messenger, IMAGE_CHANNEL).setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<String, Any?> ?: run {
                result.error("BAD_ARGS", "Expected map", null); return@setMethodCallHandler
            }
            when (call.method) {
                "burnOverlay" -> {
                    val jpegBytes = args["jpegBytes"] as? ByteArray ?: run {
                        result.error("NO_BYTES", "", null); return@setMethodCallHandler
                    }
                    bgThread.execute {
                        try {
                            val burned = NativeImageProcessor.burnOverlay(
                                jpegBytes,
                                (args["viewportAspect"] as? Double) ?: 0.5625,
                                (args["timeStr"] as? String) ?: "",
                                (args["dateStr"] as? String) ?: "",
                                (args["address"] as? String) ?: "",
                                (args["isOnline"] as? Boolean) ?: false,
                                (args["fontWhite"] as? Boolean) ?: true,
                                (args["contrast"] as? Double) ?: 0.45
                            )
                            mainHandler.post {
                                if (burned != null) result.success(burned)
                                else result.error("BURN_FAILED", "", null)
                            }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("NATIVE_ERROR", e.message, null) }
                        }
                    }
                }
                "burnFromYuv" -> {
                    val yBytes = args["yBytes"] as? ByteArray ?: run {
                        result.error("NO_Y", "", null); return@setMethodCallHandler
                    }
                    val uBytes = args["uBytes"] as? ByteArray ?: run {
                        result.error("NO_U", "", null); return@setMethodCallHandler
                    }
                    val vBytes = args["vBytes"] as? ByteArray ?: run {
                        result.error("NO_V", "", null); return@setMethodCallHandler
                    }
                    bgThread.execute {
                        try {
                            val burned = NativeImageProcessor.burnFromYuv(
                                yBytes, uBytes, vBytes,
                                (args["width"] as? Int) ?: 1920,
                                (args["height"] as? Int) ?: 1080,
                                (args["yRowStride"] as? Int) ?: 1920,
                                (args["uvRowStride"] as? Int) ?: 1920,
                                (args["uvPixelStride"] as? Int) ?: 1,
                                (args["sensorRotation"] as? Int) ?: 90,
                                (args["viewportAspect"] as? Double) ?: 0.5625,
                                (args["timeStr"] as? String) ?: "",
                                (args["dateStr"] as? String) ?: "",
                                (args["address"] as? String) ?: "",
                                (args["isOnline"] as? Boolean) ?: false,
                                (args["fontWhite"] as? Boolean) ?: true,
                                (args["contrast"] as? Double) ?: 0.45
                            )
                            mainHandler.post {
                                if (burned != null) result.success(burned)
                                else result.error("BURN_FAILED", "", null)
                            }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("NATIVE_ERROR", e.message, null) }
                        }
                    }
                }
                "processVideo" -> {
                    val inputPath = args["inputPath"] as? String ?: run {
                        result.error("NO_PATH", "", null); return@setMethodCallHandler
                    }
                    val outputPath = args["outputPath"] as? String ?: run {
                        result.error("NO_OUT", "", null); return@setMethodCallHandler
                    }
                    bgThread.execute {
                        try {
                            val ok = NativeVideoPostProcessor.process(
                                inputPath, outputPath,
                                (args["startTimeMs"] as? Long)
                                    ?: (args["startTimeMs"] as? Int)?.toLong() ?: 0L,
                                (args["use24h"] as? Boolean) ?: true,
                                (args["ddMm"] as? Boolean) ?: true,
                                (args["address"] as? String) ?: "",
                                (args["isOnline"] as? Boolean) ?: false,
                                (args["fontWhite"] as? Boolean) ?: true,
                                ((args["contrast"] as? Double) ?: 0.45).toFloat()
                            )
                            mainHandler.post {
                                result.success(ok)
                            }
                        } catch (e: Exception) {
                            mainHandler.post { result.error("VIDEO_ERROR", e.message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
