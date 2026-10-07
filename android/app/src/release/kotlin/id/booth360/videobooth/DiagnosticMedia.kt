package id.booth360.videobooth
import android.content.Context
import io.flutter.plugin.common.BinaryMessenger

/** Production builds do not expose test fixture channels. */
object DiagnosticMedia {
    fun register(context: Context, messenger: BinaryMessenger) = Unit
}
