package chat.fluffy.fluffychat.nutuwu

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.speech.ModelDownloadListener
import android.speech.RecognitionListener
import android.speech.RecognitionService
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

class AndroidSpeechDictation(private val appContext: Context) :
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private sealed class RecognizerCandidate(val label: String) {
        data object SystemDefault : RecognizerCandidate("system_default")
        data class ExplicitService(val component: ComponentName) :
            RecognizerCandidate(component.flattenToShortString())
        data object OnDevice : RecognizerCandidate("on_device")
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val downloadExecutor = Executors.newSingleThreadExecutor()
    private val pendingEvents = ArrayDeque<Map<String, Any?>>()
    private val pendingCandidates = ArrayDeque<RecognizerCandidate>()
    private val failedAttempts = mutableListOf<String>()
    private val triggeredDownloads = mutableSetOf<String>()

    private var eventSink: EventChannel.EventSink? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var isActive = false
    private var sessionAttemptId = 0L
    private var hasReceivedSpeechSignal = false
    private var activeLocale = ""
    private var currentCandidate: RecognizerCandidate? = null
    private var lastWorkingCandidate: RecognizerCandidate? = null
    private var readyWatchdogRunnable: Runnable? = null

    fun attach(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(this)
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        mainHandler.post {
            eventSink = events
            if (events != null && pendingEvents.isNotEmpty()) {
                while (pendingEvents.isNotEmpty()) {
                    events.success(pendingEvents.removeFirst())
                }
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        mainHandler.post {
            eventSink = null
            pendingEvents.clear()
            isActive = false
            sessionAttemptId++
            cancelWatchdogLocked()
            pendingCandidates.clear()
            destroyRecognizerLocked()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> {
                mainHandler.post {
                    result.success(isAnyRecognizerAvailable())
                }
            }

            "listServices" -> {
                mainHandler.post {
                    result.success(listAvailableServices())
                }
            }

            "start" -> {
                val locale = call.argument<String>("locale")?.trim().orEmpty()
                val preferredService = call.argument<String>("service")?.trim().orEmpty()
                mainHandler.post {
                    startListeningLocked(locale, preferredService, result)
                }
            }

            "stop" -> {
                mainHandler.post {
                    cancelWatchdogLocked()
                    try {
                        speechRecognizer?.stopListening()
                    } catch (_: Throwable) {
                        destroyRecognizerLocked()
                    }
                    result.success(null)
                }
            }

            "cancel" -> {
                mainHandler.post {
                    isActive = false
                    sessionAttemptId++
                    cancelWatchdogLocked()
                    pendingCandidates.clear()
                    pendingEvents.clear()
                    try {
                        speechRecognizer?.cancel()
                    } catch (_: Throwable) {
                        // Ignore cancel errors during teardown.
                    }
                    destroyRecognizerLocked()
                    result.success(null)
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun isAnyRecognizerAvailable(): Boolean {
        val defaultAvailable = try {
            SpeechRecognizer.isRecognitionAvailable(appContext)
        } catch (_: Throwable) {
            false
        }
        if (defaultAvailable) return true
        if (discoverRecognitionServices().isNotEmpty()) return true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val onDevice = try {
                SpeechRecognizer.isOnDeviceRecognitionAvailable(appContext)
            } catch (_: Throwable) {
                false
            }
            if (onDevice) return true
        }
        return false
    }

    private fun getDefaultVoiceRecognitionService(): ComponentName? {
        return try {
            val raw = Settings.Secure.getString(
                appContext.contentResolver,
                "voice_recognition_service",
            )?.trim().orEmpty()
            if (raw.isEmpty()) null else ComponentName.unflattenFromString(raw)
        } catch (_: Throwable) {
            null
        }
    }

    private fun discoverRecognitionServices(): List<ComponentName> {
        return try {
            val intent = Intent(RecognitionService.SERVICE_INTERFACE)
            val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.packageManager.queryIntentServices(
                    intent,
                    PackageManager.ResolveInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                appContext.packageManager.queryIntentServices(intent, 0)
            }
            resolveInfos.mapNotNull { info ->
                val serviceInfo = info.serviceInfo ?: return@mapNotNull null
                if (!serviceInfo.exported) return@mapNotNull null
                ComponentName(serviceInfo.packageName, serviceInfo.name)
            }.distinct().sortedBy(::servicePriority)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to query RecognitionService components", t)
            emptyList()
        }
    }

    private fun servicePriority(component: ComponentName): Int {
        val pkg = component.packageName.lowercase(Locale.ROOT)
        return when {
            pkg == "com.google.android.tts" || pkg == "com.google.android.as" -> 10
            pkg.contains("iflytek") -> 20
            pkg.contains("baidu") -> 25
            pkg.contains("sogou") -> 26
            pkg == "com.google.android.googlequicksearchbox" -> 28
            pkg.contains("samsung") -> 35
            pkg.contains("huawei") || pkg.contains("hihonor") || pkg.contains("honor") -> 40
            pkg.contains("heytap") || pkg.contains("coloros") || pkg.contains("oppo") || pkg.contains("oplus") -> 41
            pkg.contains("vivo") || pkg.contains("bbk") -> 42
            // Xiaomi's built-in AsrService often rejects third-party apps with
            // ERROR_INSUFFICIENT_PERMISSIONS, so try it after general engines.
            pkg.contains("xiaomi") || pkg.contains("miui") -> 45
            else -> 50
        }
    }

    private fun listAvailableServices(): List<Map<String, Any?>> {
        val defaultComponent = getDefaultVoiceRecognitionService()
        val pm = appContext.packageManager
        val list = mutableListOf<Map<String, Any?>>()
        for (component in discoverRecognitionServices()) {
            val label = try {
                val appInfo = pm.getApplicationInfo(component.packageName, 0)
                pm.getApplicationLabel(appInfo)?.toString()?.trim().orEmpty()
            } catch (_: Throwable) {
                ""
            }.ifEmpty { component.packageName }
            list.add(
                mapOf(
                    "id" to component.flattenToShortString(),
                    "package" to component.packageName,
                    "label" to label,
                    "isDefault" to (component == defaultComponent),
                ),
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val onDevice = try {
                SpeechRecognizer.isOnDeviceRecognitionAvailable(appContext)
            } catch (_: Throwable) {
                false
            }
            if (onDevice) {
                list.add(
                    mapOf(
                        "id" to "on_device",
                        "package" to "android",
                        "label" to "Android On-Device",
                        "isDefault" to false,
                    ),
                )
            }
        }
        return list
    }

    private fun buildCandidateEngines(preferredService: String = ""): List<RecognizerCandidate> {
        val cleanPreferred = preferredService.trim()
        if (cleanPreferred.isNotEmpty()) {
            if (cleanPreferred == "on_device") {
                return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    listOf(RecognizerCandidate.OnDevice)
                } else {
                    emptyList()
                }
            }
            val parsed = ComponentName.unflattenFromString(cleanPreferred)
            if (parsed != null) {
                return listOf(RecognizerCandidate.ExplicitService(parsed))
            }
        }
        val discovered = discoverRecognitionServices()
        val defaultComponent = getDefaultVoiceRecognitionService()
        val defaultRecognitionAvailable = try {
            SpeechRecognizer.isRecognitionAvailable(appContext)
        } catch (_: Throwable) {
            false
        }

        val candidates = ArrayList<RecognizerCandidate>()
        fun addUnique(candidate: RecognizerCandidate) {
            if (!candidates.contains(candidate)) {
                candidates.add(candidate)
            }
        }

        lastWorkingCandidate?.let { cached ->
            when (cached) {
                is RecognizerCandidate.ExplicitService -> {
                    if (discovered.contains(cached.component)) addUnique(cached)
                }
                RecognizerCandidate.SystemDefault -> {
                    if (defaultRecognitionAvailable && defaultComponent != null) {
                        addUnique(cached)
                    }
                }
                RecognizerCandidate.OnDevice -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        SpeechRecognizer.isOnDeviceRecognitionAvailable(appContext)
                    ) {
                        addUnique(cached)
                    }
                }
            }
        }

        // Only try system default first when Android actually has a configured
        // voice_recognition_service (otherwise AOSP immediately fires ERROR_CLIENT).
        if (defaultRecognitionAvailable && (defaultComponent != null || discovered.isEmpty())) {
            addUnique(RecognizerCandidate.SystemDefault)
        }

        for (component in discovered) {
            // Avoid double-trying the exact same service if SystemDefault already targets it.
            if (defaultComponent != null &&
                component == defaultComponent &&
                candidates.contains(RecognizerCandidate.SystemDefault)
            ) {
                continue
            }
            addUnique(RecognizerCandidate.ExplicitService(component))
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val onDeviceAvailable = try {
                SpeechRecognizer.isOnDeviceRecognitionAvailable(appContext)
            } catch (_: Throwable) {
                false
            }
            if (onDeviceAvailable) {
                addUnique(RecognizerCandidate.OnDevice)
            }
        }

        return candidates
    }

    private fun startListeningLocked(
        locale: String,
        preferredService: String,
        result: MethodChannel.Result,
    ) {
        val hasAudioPermission = ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
        if (!hasAudioPermission) {
            result.error("insufficient_permissions", "RECORD_AUDIO permission not granted", null)
            return
        }

        val candidates = buildCandidateEngines(preferredService)
        if (candidates.isEmpty()) {
            result.error(
                "recognizer_unavailable",
                "No Android speech recognition service is available on this device",
                null,
            )
            return
        }

        cancelWatchdogLocked()
        destroyRecognizerLocked()
        pendingEvents.clear()
        pendingCandidates.clear()
        failedAttempts.clear()
        candidates.forEach(pendingCandidates::addLast)
        activeLocale = locale
        isActive = true

        if (tryNextCandidateLocked()) {
            result.success(true)
        } else {
            isActive = false
            result.error(
                "recognizer_unavailable",
                "Failed to initialize any speech recognition service",
                null,
            )
        }
    }

    private fun createRecognizerFor(candidate: RecognizerCandidate): SpeechRecognizer {
        return when (candidate) {
            RecognizerCandidate.SystemDefault ->
                SpeechRecognizer.createSpeechRecognizer(appContext)
            is RecognizerCandidate.ExplicitService ->
                SpeechRecognizer.createSpeechRecognizer(appContext, candidate.component)
            RecognizerCandidate.OnDevice -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    SpeechRecognizer.createOnDeviceSpeechRecognizer(appContext)
                } else {
                    SpeechRecognizer.createSpeechRecognizer(appContext)
                }
            }
        }
    }

    private fun tryNextCandidateLocked(): Boolean {
        cancelWatchdogLocked()
        destroyRecognizerLocked()

        while (pendingCandidates.isNotEmpty() && isActive) {
            val candidate = pendingCandidates.removeFirst()
            val recognizer = try {
                createRecognizerFor(candidate)
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to create recognizer for ${candidate.label}", t)
                if (lastWorkingCandidate == candidate) {
                    lastWorkingCandidate = null
                }
                continue
            }

            val attemptId = ++sessionAttemptId
            currentCandidate = candidate
            hasReceivedSpeechSignal = false
            speechRecognizer = recognizer

            val effectiveLocale = resolveEffectiveLocale(activeLocale)
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                )
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, appContext.packageName)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 2500L)
                putExtra(
                    RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS,
                    2000L,
                )
                if (effectiveLocale.isNotEmpty()) {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, effectiveLocale)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, effectiveLocale)
                }
            }

            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    if (!isActive || attemptId != sessionAttemptId) return
                    markEngineReadyLocked(candidate)
                    emit(mapOf("type" to "ready", "service" to candidate.label))
                }

                override fun onBeginningOfSpeech() {
                    if (!isActive || attemptId != sessionAttemptId) return
                    markEngineReadyLocked(candidate)
                    emit(mapOf("type" to "beginning"))
                }

                override fun onRmsChanged(rmsdB: Float) {
                    if (!isActive || attemptId != sessionAttemptId) return
                    cancelWatchdogLocked()
                    emit(mapOf("type" to "rms", "rms" to rmsdB.toDouble()))
                }

                override fun onBufferReceived(buffer: ByteArray?) {
                    // Not needed.
                }

                override fun onEndOfSpeech() {
                    if (!isActive || attemptId != sessionAttemptId) return
                    cancelWatchdogLocked()
                    emit(mapOf("type" to "end"))
                }

                override fun onError(error: Int) {
                    if (!isActive || attemptId != sessionAttemptId) return
                    cancelWatchdogLocked()
                    val reason = mapErrorCode(error)
                    Log.w(
                        TAG,
                        "Recognizer ${candidate.label} (locale=$effectiveLocale) error code=$error ($reason), ready=$hasReceivedSpeechSignal, remaining=${pendingCandidates.size}",
                    )
                    val downloadTriggered =
                        (error == 12 || error == 13) &&
                            triggerLanguagePackDownloadIfSupported(recognizer, intent, candidate, effectiveLocale)
                    if (!hasReceivedSpeechSignal) {
                        val suffix = if (downloadTriggered) "$reason(downloading_$effectiveLocale)" else reason
                        failedAttempts.add("${candidate.label}:$suffix")
                    }
                    if (!hasReceivedSpeechSignal &&
                        isRetryableStartupError(error) &&
                        pendingCandidates.isNotEmpty()
                    ) {
                        if (lastWorkingCandidate == candidate) {
                            lastWorkingCandidate = null
                        }
                        mainHandler.post {
                            if (isActive && attemptId == sessionAttemptId) {
                                if (!tryNextCandidateLocked()) {
                                    isActive = false
                                    emit(
                                        mapOf(
                                            "type" to "error",
                                            "code" to error,
                                            "reason" to reason,
                                            "service" to formatFailedServiceSummary(candidate.label),
                                        ),
                                    )
                                }
                            }
                        }
                        return
                    }

                    if (!hasReceivedSpeechSignal && lastWorkingCandidate == candidate) {
                        lastWorkingCandidate = null
                    }
                    isActive = false
                    emit(
                        mapOf(
                            "type" to "error",
                            "code" to error,
                            "reason" to reason,
                            "service" to formatFailedServiceSummary(candidate.label),
                        ),
                    )
                    destroyRecognizerLocked()
                }

                override fun onResults(results: Bundle?) {
                    if (!isActive || attemptId != sessionAttemptId) return
                    cancelWatchdogLocked()
                    isActive = false
                    val text = extractRecognizedText(results)
                    if (text.isNotEmpty()) {
                        lastWorkingCandidate = candidate
                    }
                    emit(mapOf("type" to "final", "text" to text))
                    destroyRecognizerLocked()
                }

                override fun onPartialResults(partialResults: Bundle?) {
                    if (!isActive || attemptId != sessionAttemptId) return
                    val text = extractRecognizedText(partialResults)
                    if (text.isNotEmpty()) {
                        markEngineReadyLocked(candidate)
                        emit(mapOf("type" to "partial", "text" to text))
                    }
                }

                override fun onEvent(eventType: Int, params: Bundle?) {
                    // Not needed.
                }
            })

            try {
                recognizer.startListening(intent)
                scheduleReadyWatchdogLocked(attemptId, candidate)
                return true
            } catch (t: Throwable) {
                Log.w(TAG, "startListening failed for ${candidate.label}", t)
                if (lastWorkingCandidate == candidate) {
                    lastWorkingCandidate = null
                }
                destroyRecognizerLocked()
            }
        }

        return false
    }

    private fun markEngineReadyLocked(candidate: RecognizerCandidate) {
        hasReceivedSpeechSignal = true
        lastWorkingCandidate = candidate
        cancelWatchdogLocked()
    }

    private fun scheduleReadyWatchdogLocked(attemptId: Long, candidate: RecognizerCandidate) {
        cancelWatchdogLocked()
        val timeoutMs = if (pendingCandidates.isNotEmpty()) 2500L else 4500L
        val runnable = Runnable {
            if (!isActive || attemptId != sessionAttemptId || hasReceivedSpeechSignal) return@Runnable
            Log.w(
                TAG,
                "Recognizer ${candidate.label} timed out before ready (${timeoutMs}ms), remaining=${pendingCandidates.size}",
            )
            failedAttempts.add("${candidate.label}:recognizer_timeout")
            if (lastWorkingCandidate == candidate) {
                lastWorkingCandidate = null
            }
            if (pendingCandidates.isNotEmpty()) {
                if (!tryNextCandidateLocked()) {
                    isActive = false
                    emit(
                        mapOf(
                            "type" to "error",
                            "code" to -1,
                            "reason" to "recognizer_timeout",
                            "service" to formatFailedServiceSummary(candidate.label),
                        ),
                    )
                }
            } else {
                isActive = false
                destroyRecognizerLocked()
                emit(
                    mapOf(
                        "type" to "error",
                        "code" to -1,
                        "reason" to "recognizer_timeout",
                        "service" to formatFailedServiceSummary(candidate.label),
                    ),
                )
            }
        }
        readyWatchdogRunnable = runnable
        mainHandler.postDelayed(runnable, timeoutMs)
    }

    private fun cancelWatchdogLocked() {
        readyWatchdogRunnable?.let(mainHandler::removeCallbacks)
        readyWatchdogRunnable = null
    }

    private fun resolveEffectiveLocale(requestedLocale: String): String {
        val trimmed = requestedLocale.trim()
        if (trimmed.isNotEmpty()) return trimmed
        val locale = Locale.getDefault()
        val lang = locale.language.lowercase(Locale.ROOT)
        val country = locale.country.uppercase(Locale.ROOT)
        // Xiaomi/Chinese Android reports `zh-Hans-CN`, which GoogleTTSRecognitionService
        // rejects with ERROR_LANGUAGE_NOT_SUPPORTED (12); normalize to standard BCP-47.
        if (lang == "zh") {
            return when (country) {
                "TW" -> "zh-TW"
                "HK", "MO" -> "zh-HK"
                else -> "zh-CN"
            }
        }
        return if (country.isNotEmpty()) "$lang-$country" else lang
    }

    private fun triggerLanguagePackDownloadIfSupported(
        recognizer: SpeechRecognizer,
        intent: Intent,
        candidate: RecognizerCandidate,
        locale: String,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        val key = "${candidate.label}|$locale"
        if (!triggeredDownloads.add(key)) return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                recognizer.triggerModelDownload(
                    intent,
                    downloadExecutor,
                    object : ModelDownloadListener {
                        override fun onProgress(completedPercent: Int) {
                            Log.i(TAG, "Speech model download ${candidate.label} ($locale): $completedPercent%")
                        }

                        override fun onSuccess() {
                            Log.i(TAG, "Speech model download completed: ${candidate.label} ($locale)")
                        }

                        override fun onScheduled() {
                            Log.i(TAG, "Speech model download scheduled: ${candidate.label} ($locale)")
                        }

                        override fun onError(error: Int) {
                            Log.w(TAG, "Speech model download failed: ${candidate.label} ($locale) code=$error")
                            triggeredDownloads.remove(key)
                        }
                    },
                )
            } else {
                recognizer.triggerModelDownload(intent)
            }
            true
        } catch (t: Throwable) {
            Log.w(TAG, "triggerModelDownload failed for ${candidate.label} ($locale)", t)
            triggeredDownloads.remove(key)
            false
        }
    }

    private fun formatFailedServiceSummary(fallbackLabel: String): String {
        if (failedAttempts.isEmpty()) return fallbackLabel
        return failedAttempts.joinToString("; ")
    }

    private fun isRetryableStartupError(code: Int): Boolean = when (code) {
        SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
        SpeechRecognizer.ERROR_NETWORK,
        SpeechRecognizer.ERROR_SERVER,
        SpeechRecognizer.ERROR_CLIENT,
        // FluffyChat already verified its own RECORD_AUDIO permission before
        // starting; an ERROR_INSUFFICIENT_PERMISSIONS from a RecognitionService
        // means that specific OEM service rejected the caller or lacks its own
        // permission, so try the next installed engine.
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS,
        11, // ERROR_SERVER_DISCONNECTED
        12, // ERROR_LANGUAGE_NOT_SUPPORTED
        13, // ERROR_LANGUAGE_UNAVAILABLE
        14, // ERROR_CANNOT_CHECK_SUPPORT
        15, // ERROR_CANNOT_LISTEN_TO_DOWNLOAD_EVENTS
        -> true
        else -> false
    }

    private fun extractRecognizedText(bundle: Bundle?): String {
        if (bundle == null) return ""
        val matches = bundle.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        val stable = matches?.firstOrNull()?.trim().orEmpty()
        val unstable = bundle.getStringArrayList(EXTRA_UNSTABLE_TEXT)
            ?.firstOrNull()
            ?.trim()
            .orEmpty()
        if (unstable.isEmpty()) return stable
        if (stable.isEmpty()) return unstable
        return if (stable.endsWith(unstable)) stable else "$stable$unstable"
    }

    private fun emit(payload: Map<String, Any?>) {
        mainHandler.post {
            val sink = eventSink
            if (sink != null) {
                sink.success(payload)
            } else if (isActive || payload["type"] == "error") {
                if (pendingEvents.size >= MAX_PENDING_EVENTS) {
                    pendingEvents.removeFirst()
                }
                pendingEvents.addLast(payload)
            }
        }
    }

    private fun destroyRecognizerLocked() {
        val recognizer = speechRecognizer ?: return
        speechRecognizer = null
        try {
            recognizer.setRecognitionListener(null)
            recognizer.destroy()
        } catch (_: Throwable) {
            // Ignore teardown errors.
        }
    }

    private fun mapErrorCode(code: Int): String = when (code) {
        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network_timeout"
        SpeechRecognizer.ERROR_NETWORK -> "network"
        SpeechRecognizer.ERROR_AUDIO -> "audio"
        SpeechRecognizer.ERROR_SERVER -> "server"
        SpeechRecognizer.ERROR_CLIENT -> "client"
        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "speech_timeout"
        SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "insufficient_permissions"
        10 -> "too_many_requests"
        11 -> "server_disconnected"
        12 -> "language_not_supported"
        13 -> "language_unavailable"
        14 -> "cannot_check_support"
        15 -> "cannot_listen_to_download_events"
        else -> "unknown"
    }

    companion object {
        private const val TAG = "AndroidSpeechDictation"
        private const val MAX_PENDING_EVENTS = 32
        const val METHOD_CHANNEL = "chat.fluffy/speech_dictation"
        const val EVENT_CHANNEL = "chat.fluffy/speech_dictation/events"
        private const val EXTRA_UNSTABLE_TEXT = "android.speech.extra.UNSTABLE_TEXT"
    }
}
