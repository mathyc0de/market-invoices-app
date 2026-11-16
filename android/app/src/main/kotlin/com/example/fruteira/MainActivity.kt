package com.example.fruteira

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Receives shared list files opened in (ACTION_VIEW) or shared to
 * (ACTION_SEND) the app and hands their text to Dart through
 * [CHANNEL]. See lib/methods/incoming_list_channel.dart.
 */
class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private var channel: MethodChannel? = null

    // All fields below are only touched on the main thread.
    private var pendingFile: Map<String, String>? = null
    private var waitingInitialResult: MethodChannel.Result? = null
    private var readsInFlight = 0
    private var dartReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A restored activity gets its original intent again: don't re-import.
        if (savedInstanceState == null) handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }

    // The app has no route-based deep links. Without this, Flutter forwards the
    // content:// URI of an opened file to the Navigator as a route name.
    override fun shouldHandleDeeplinking(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitialFile" -> {
                        dartReady = true
                        val file = pendingFile
                        when {
                            file != null -> {
                                pendingFile = null
                                result.success(file)
                            }
                            readsInFlight > 0 -> {
                                waitingInitialResult?.success(null)
                                waitingInitialResult = result
                            }
                            else -> result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> streamExtra(intent)
            else -> null
        } ?: return

        readsInFlight++
        ioExecutor.execute {
            val file = readFile(uri)
            mainHandler.post {
                readsInFlight--
                deliver(file)
            }
        }
    }

    private fun deliver(file: Map<String, String>) {
        val waiting = waitingInitialResult
        if (waiting != null) {
            waitingInitialResult = null
            waiting.success(file)
            return
        }
        val currentChannel = channel
        if (!dartReady || currentChannel == null) {
            pendingFile = file
            return
        }
        currentChannel.invokeMethod("onFileReceived", file, object : MethodChannel.Result {
            override fun success(result: Any?) {}

            // Dart handler not registered yet: keep it for takeInitialFile.
            override fun error(code: String, message: String?, details: Any?) {
                pendingFile = file
            }

            override fun notImplemented() {
                pendingFile = file
            }
        })
    }

    private fun readFile(uri: Uri): Map<String, String> = try {
        mapOf("content" to readText(uri))
    } catch (e: FileTooLargeException) {
        mapOf("error" to "O arquivo é grande demais para ser uma lista do Market Invoices.")
    } catch (e: Exception) {
        mapOf("error" to "Não foi possível ler o arquivo recebido.")
    }

    private fun readText(uri: Uri): String {
        val input = contentResolver.openInputStream(uri)
            ?: throw IOException("Could not open $uri")
        input.use { stream ->
            val buffer = ByteArrayOutputStream()
            val chunk = ByteArray(8 * 1024)
            var total = 0
            while (true) {
                val read = stream.read(chunk)
                if (read < 0) break
                total += read
                if (total > MAX_FILE_BYTES) throw FileTooLargeException()
                buffer.write(chunk, 0, read)
            }
            return String(buffer.toByteArray(), Charsets.UTF_8)
        }
    }

    @Suppress("DEPRECATION")
    private fun streamExtra(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
        }

    private class FileTooLargeException : IOException()

    companion object {
        private const val CHANNEL = "market_invoices/incoming_list"
        private const val MAX_FILE_BYTES = 2 * 1024 * 1024
    }
}
