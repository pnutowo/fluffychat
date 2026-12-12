package chat.fluffy.fluffychat.nutuwu

import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
    }


    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return provideEngine(getApplicationContext())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // do nothing, because the engine was been configured in provideEngine
    }

    // Prevent Flutter engine gets destroyed on back button close.
    override fun createFlutterFragment(): FlutterFragment =
        super.createFlutterFragment().apply {
            arguments?.putBoolean("destroy_engine_with_fragment", false)
        }

    companion object {
        var engine: FlutterEngine? = null
        private var speechDictation: AndroidSpeechDictation? = null
        fun provideEngine(context: Context): FlutterEngine {
            val eng = engine ?: FlutterEngine(context, emptyArray(), true, false)
            engine = eng
            val dictation = speechDictation ?: AndroidSpeechDictation(context.applicationContext)
            speechDictation = dictation
            dictation.attach(eng)
            MethodChannel(
                eng.dartExecutor.binaryMessenger,
                "chat.fluffy/system_proxy",
            ).setMethodCallHandler { call, result ->
                if (call.method != "getDefaultProxy") {
                    result.notImplemented()
                } else {
                    val connectivity = context.getSystemService(
                        Context.CONNECTIVITY_SERVICE,
                    ) as ConnectivityManager
                    val network = connectivity.activeNetwork
                    val activeProxy = network
                        ?.let(connectivity::getLinkProperties)
                        ?.httpProxy
                    val vpnProxy = connectivity.allNetworks
                        .asSequence()
                        .filter { vpnNetwork ->
                            connectivity.getNetworkCapabilities(vpnNetwork)
                                ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
                        }
                        .mapNotNull { vpnNetwork ->
                            connectivity.getLinkProperties(vpnNetwork)?.httpProxy
                        }
                        .firstOrNull()
                    val proxy = activeProxy ?: vpnProxy ?: connectivity.defaultProxy
                    val hasPacFile = !proxy?.pacFileUrl?.toString().isNullOrEmpty()
                    if (
                        proxy == null || proxy.host.isNullOrBlank() ||
                        proxy.port <= 0 || hasPacFile
                    ) {
                        result.success(null)
                    } else {
                        result.success(
                            mapOf(
                                "host" to proxy.host,
                                "port" to proxy.port,
                                "exclusions" to proxy.exclusionList.toList(),
                            ),
                        )
                    }
                }
            }
            return eng
        }

        // Make push services run in the same engine.
        // https://codeberg.org/UnifiedPush/flutter-connector/src/branch/main/unifiedpush_android/android/src/main/kotlin/org/unifiedpush/flutter/connector/UnifiedPushService.kt#L17-L32
        fun provideRunningEngine(context: Context): FlutterEngine {
            var eng = engine
            if (eng == null) {
                eng = provideEngine(context)
                eng.getLocalizationPlugin().sendLocalesToFlutter(
                    context.getResources().getConfiguration())
                eng.getDartExecutor().executeDartEntrypoint(
                    DartEntrypoint.createDefault())
            }
            return eng
        }
    }
}
