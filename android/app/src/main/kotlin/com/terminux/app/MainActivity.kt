package com.terminux.app

import com.terminux.app.bridge.ControlChannel
import com.terminux.app.bridge.MetricsStreamHandler
import com.terminux.app.capability.CapabilityProbe
import com.terminux.app.shizuku.ShizukuManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var control: ControlChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ShizukuManager.init(applicationContext, nonProviderProcess = false)
        // Capabilities depend on Power Mode: re-probe whenever Shizuku's state changes.
        ShizukuManager.onStateChanged = { Thread { CapabilityProbe.probe(applicationContext) }.start() }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        control = ControlChannel(this).also {
            MethodChannel(messenger, "terminux/control").setMethodCallHandler(it)
        }
        EventChannel(messenger, "terminux/metrics").setStreamHandler(MetricsStreamHandler(applicationContext))
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        control?.dispose()
        control = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
