package com.herald.herald_flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import com.herald.fcm.HeraldMessagingService
import com.herald.sdk.ContentCard
import com.herald.sdk.DeviceDataCollection
import com.herald.sdk.Herald
import com.herald.sdk.HeraldOptions
import com.herald.sdk.InAppDisplayDecision
import com.herald.sdk.InAppMessageDelegate
import com.herald.sdk.LogLevel
import com.herald.ui.HeraldInAppPresenter
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** Forwards the Dart API to the native Herald SDK (herald-core, herald-ui, herald-fcm). */
class HeraldFlutterPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, PluginRegistry.NewIntentListener {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null
    private var binding: ActivityPluginBinding? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "herald_flutter")
        channel.setMethodCallHandler(this)
        scope.launch { Herald.contentCards.collect { cards -> channel.invokeMethod("contentCardsChanged", cards.map(::cardMap)) } }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
        if (Herald.inAppMessageDelegate === delegate) Herald.inAppMessageDelegate = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val reply: Any? = when (call.method) {
            "configure" -> {
                Herald.configure(context, call.arg("appKey")!!, call.arg("endpoint")!!, options(call.arg("options") ?: emptyMap()))
                if (Herald.inAppMessagePresenter == null) HeraldInAppPresenter.install()
                HeraldMessagingService.syncToken(context)
            }
            "identify" -> Herald.identify(call.arg("userId")!!, call.arg("traits") ?: emptyMap())
            "setUserToken" -> Herald.setUserToken(call.arg("token"))
            "reset" -> Herald.reset()
            "heraldId" -> Herald.heraldId
            "track" -> Herald.track(call.arg("event")!!, call.arg("properties") ?: emptyMap(), call.arg("schemaVersion"))
            "screen" -> Herald.screen(call.arg("name")!!, call.arg("properties") ?: emptyMap())
            "trackPurchase" -> Herald.trackPurchase(
                call.arg("productId")!!,
                call.arg<Number>("price")!!.toDouble(),
                call.arg("currency")!!,
                call.arg<Number>("quantity")?.toInt() ?: 1,
                call.arg("properties") ?: emptyMap(),
            )
            "setAttribute" -> Herald.setAttribute(call.arg("key")!!, call.argument<Any?>("value"))
            "setAttributes" -> Herald.setAttributes(call.arg("attributes") ?: emptyMap())
            "setEmail" -> Herald.setEmail(call.arg("email"))
            "setPhone" -> Herald.setPhone(call.arg("phone"))
            "flush" -> Herald.flush()
            "setEnabled" -> Herald.setEnabled(call.arg("enabled")!!)
            "isEnabled" -> Herald.isEnabled(context)
            "wipeData" -> Herald.wipeData()
            "requestPushAuthorization" -> {
                val current = activity ?: return result.error("no_activity", "requestPushAuthorization needs an attached activity", null)
                Herald.requestPushAuthorization(current)
            }
            "setPushToken" -> Herald.setPushToken(call.arg("token")!!)
            "contentCards" -> Herald.contentCards.value.map(::cardMap)
            "refreshContentCards" -> Herald.refreshContentCards()
            "logImpression" -> card(call)?.let(Herald::logImpression)
            "logClick" -> card(call)?.let(Herald::logClick)
            "logDismissal" -> card(call)?.let(Herald::logDismissal)
            "setInAppMessageHandler" -> {
                Herald.inAppMessageDelegate = if (call.arg<Boolean>("enabled") == true) delegate else null
            }
            "showNext" -> Herald.showNext()
            else -> return result.notImplemented()
        }
        result.success(reply.takeUnless { it == Unit })
    }

    private fun <T> MethodCall.arg(key: String): T? = argument<T>(key)

    /** A card the app logs by id; one no longer in the list (expired, dismissed, another user) is skipped. */
    private fun card(call: MethodCall): ContentCard? = Herald.contentCards.value.firstOrNull { it.id == call.arg<String>("id") }

    // In-app messages: the Dart handler answers asynchronously, so a message is kept pending (LATER) while it
    // decides; its answer is stored and the message offered again with showNext(). Main thread only.
    private val answers = mutableMapOf<String, InAppDisplayDecision>()
    private val asking = mutableSetOf<String>()

    private val delegate = InAppMessageDelegate { message ->
        answers.remove(message.id)?.let { return@InAppMessageDelegate it }
        if (asking.add(message.id)) {
            val args = mapOf(
                "id" to message.id,
                "type" to message.type.name.lowercase(),
                "priority" to message.priority,
                "header" to message.content.header,
                "body" to message.content.body,
                "imageUrl" to message.content.imageUrl,
                "decisionId" to message.decisionId,
            )
            channel.invokeMethod(
                "shouldDisplayInAppMessage",
                args,
                object : MethodChannel.Result {
                    override fun success(result: Any?) = answer(message.id, result as? String)
                    override fun error(code: String, msg: String?, details: Any?) = answer(message.id, "display")
                    override fun notImplemented() = answer(message.id, "display")
                },
            )
        }
        InAppDisplayDecision.LATER
    }

    private fun answer(id: String, choice: String?) {
        asking.remove(id)
        val decision = when (choice) {
            "later" -> return
            "discard" -> InAppDisplayDecision.DISCARD
            else -> InAppDisplayDecision.DISPLAY
        }
        answers[id] = decision
        Herald.showNext()
    }

    // Push opens: the activity's launch intent and later ones.

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addOnNewIntentListener(this)
        Herald.handleNotificationIntent(binding.activity.intent)
    }

    override fun onNewIntent(intent: Intent): Boolean = Herald.handleNotificationIntent(intent)

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        binding = null
        activity = null
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addOnNewIntentListener(this)
    }

    companion object {
        internal fun options(m: Map<String, Any?>): HeraldOptions {
            var o = HeraldOptions()
            (m["deviceDataCollection"] as? String)?.let { o = o.copy(deviceDataCollection = DeviceDataCollection.valueOf(it.uppercase())) }
            (m["flushInterval"] as? Number)?.let { o = o.copy(flushIntervalSeconds = it.toLong()) }
            (m["flushAt"] as? Number)?.let { o = o.copy(flushAt = it.toInt()) }
            (m["foregroundSessionTimeout"] as? Number)?.let { o = o.copy(foregroundSessionTimeoutMinutes = it.toLong() / 60) }
            (m["backgroundSessionTimeout"] as? Number)?.let { o = o.copy(backgroundSessionTimeoutMinutes = it.toLong() / 60) }
            (m["inAppMinimumInterval"] as? Number)?.let { o = o.copy(inAppMinimumIntervalSeconds = it.toLong()) }
            (m["logLevel"] as? String)?.let { o = o.copy(logLevel = logLevel(it)) }
            (m["trackLifecycleEvents"] as? Boolean)?.let { o = o.copy(trackLifecycleEvents = it) }
            (m["trackDeepLinks"] as? Boolean)?.let { o = o.copy(trackDeepLinks = it) }
            (m["trackDeepLinkQuery"] as? Boolean)?.let { o = o.copy(trackDeepLinkQuery = it) }
            (m["trackExternalPushes"] as? Boolean)?.let { o = o.copy(trackExternalPushes = it) }
            return o
        }

        private fun logLevel(name: String) = when (name) {
            "none" -> LogLevel.NONE
            "error" -> LogLevel.ERROR
            "warning" -> LogLevel.WARN
            "info" -> LogLevel.INFO
            else -> LogLevel.DEBUG
        }

        internal fun cardMap(c: ContentCard): Map<String, Any?> = mapOf(
            "id" to c.id,
            "type" to c.type.name.lowercase(),
            "title" to c.title,
            "body" to c.body,
            "cta" to c.cta,
            "imageUrl" to c.imageUrl,
            "url" to c.url,
            "extras" to c.extras,
            "pinned" to c.pinned,
            "dismissible" to c.dismissible,
            "categories" to c.categories,
            "createdAt" to c.createdAt,
            "expiresAt" to c.expiresAt,
            "viewed" to c.viewed,
            "clicked" to c.clicked,
            "dismissed" to c.dismissed,
            "decisionId" to c.decisionId,
            "videoUrl" to c.videoUrl,
            "videoAutoplay" to c.videoAutoplay,
        )
    }
}
