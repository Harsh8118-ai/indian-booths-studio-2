package com.indianbooths.indian_booths_studio

import android.content.Context
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaRecorder
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.indianbooths.studio/storage"
        ).setMethodCallHandler { call, result ->
            if (call.method == "getAvailableBytes") {
                try {
                    val path = call.argument<String>("path") ?: filesDir.absolutePath
                    val stat = StatFs(path)
                    result.success(stat.availableBytes)
                } catch (e: Exception) {
                    result.error("STORAGE_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.indianbooths.studio/camera_capabilities"
        ).setMethodCallHandler { call, result ->
            if (call.method == "probeCamera") {
                val cameraId = call.argument<String>("cameraId")
                if (cameraId.isNullOrBlank()) {
                    result.error("INVALID_ARG", "cameraId is required.", null)
                    return@setMethodCallHandler
                }
                try {
                    val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
                    val chars = manager.getCameraCharacteristics(cameraId)
                    val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                    val afModes = chars.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES) ?: IntArray(0)
                    val maxAfRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
                    val maxAeRegions = chars.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
                    val supportsTapToFocus = maxAfRegions > 0 && afModes.any {
                        it != CameraCharacteristics.CONTROL_AF_MODE_OFF
                    }
                    val streamMap = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                    val jpegSizes = streamMap?.getOutputSizes(ImageFormat.JPEG)
                    val videoSizes = streamMap?.getOutputSizes(MediaRecorder::class.java)
                    val supportsPhoto = jpegSizes != null && jpegSizes.isNotEmpty()
                    val supportsVideo = videoSizes != null && videoSizes.isNotEmpty()
                    val supportedVideoHeights =
                        videoSizes?.map { minOf(it.width, it.height) }?.toSortedSet()?.toList()
                            ?: emptyList()
                    val supportedPhotoHeights =
                        jpegSizes?.map { minOf(it.width, it.height) }?.toSortedSet()?.toList()
                            ?: emptyList()
                    result.success(
                        mapOf(
                            "verified" to true,
                            "supportsPhoto" to supportsPhoto,
                            "supportsVideo" to supportsVideo,
                            "supportsFlash" to hasFlash,
                            // FLASH_INFO_AVAILABLE confirms a flash unit exists, NOT that continuous
                            // torch mode works reliably across OEM Camera2/CameraX implementations.
                            "supportsTorch" to false,
                            "torchVerified" to false,
                            "supportsTapToFocus" to supportsTapToFocus,
                            "supportsExposurePoint" to (maxAeRegions > 0),
                            "supportsQualitySelection" to (supportedPhotoHeights.size > 1),
                            "maxPhotoHeight" to (supportedPhotoHeights.maxOrNull() ?: 0),
                            "maxVideoHeight" to (supportedVideoHeights.maxOrNull() ?: 0),
                            "supportedPhotoShortEdges" to supportedPhotoHeights,
                            "supportedVideoShortEdges" to supportedVideoHeights,
                        )
                    )
                } catch (e: Exception) {
                    result.error("CAPABILITY_PROBE_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}
