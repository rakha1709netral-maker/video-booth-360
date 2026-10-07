package id.booth360.videobooth

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var renderer: BoothRenderer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DiagnosticMedia.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        val renderer = BoothRenderer(applicationContext)
        this.renderer = renderer
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "id.booth360/media").setMethodCallHandler(renderer)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "id.booth360/media_progress").setStreamHandler(renderer)
    }

    override fun onDestroy() {
        renderer?.dispose()
        super.onDestroy()
    }
}
