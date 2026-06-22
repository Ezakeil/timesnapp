package com.example.anti_fraud_timestamp_camera

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "anti_fraud_timestamp/native_video"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startRecording" -> {
                    val args = call.arguments as? Map<String, Any>
                    val ok = NativeVideoRecorder.startRecording(args ?: emptyMap())
                    result.success(ok)
                }
                "pushCameraFrame" -> {
                    val map = call.arguments as? Map<String, Any>
                    val bytes = map?.get("bytes") as? ByteArray
                    if (bytes != null) {
                        val ok = NativeVideoRecorder.pushCameraFrame(bytes)
                        result.success(ok)
                    } else {
                        result.error("NO_BYTES", "No bytes provided", null)
                    }
                }
                "pushOverlayFrame" -> {
                    val map = call.arguments as? Map<String, Any>
                    val bytes = map?.get("bytes") as? ByteArray
                    if (bytes != null) {
                        val ok = NativeVideoRecorder.pushOverlayFrame(bytes)
                        result.success(ok)
                    } else {
                        result.error("NO_BYTES", "No bytes provided", null)
                    }
                }
                "stopRecording" -> {
                    val path = NativeVideoRecorder.stopRecording()
                    result.success(path)
                }
                else -> result.notImplemented()
            }
        }
    }
}
