package com.herald.herald_flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import com.herald.fcm.HeraldMessagingService
import com.herald.sdk.Banner
import com.herald.sdk.ContentCard
import com.herald.sdk.DeviceDataCollection
import com.herald.sdk.Herald
import com.herald.sdk.HeraldOptions
import com.herald.sdk.InAppDisplayDecision
import com.herald.sdk.InAppMessageDelegate
import com.herald.sdk.LogLevel
import com.herald.ui.HeraldInAppPresenter
import com.herald.ui.registerAnchor
import io.flutter.embedding.android.FlutterView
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
import kotlin.math.roundToInt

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
            "experience" -> Herald.experience(call.arg("key")!!)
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
            "banner" -> Herald.banner(call.arg("placement") ?: "")?.let(::bannerMap)
            "logBannerImpression" -> banner(call)?.let(Herald::logImpression)
            "logBannerClick" -> banner(call)?.let(Herald::logClick)
            "setInAppMessageHandler" -> {
                Herald.inAppMessageDelegate = if (call.arg<Boolean>("enabled") == true) delegate else null
            }
            "showNext" -> Herald.showNext()
            // True once placed: Dart sends the rect again otherwise. Without an activity it is placed on attach.
            "registerAnchor" -> {
                fun n(key: String) = call.arg<Number>(key)?.toDouble() ?: 0.0
                // Flutter's logical pixels are dp from the Flutter view's top left.
                val rect = pixels(n("x"), n("y"), n("width"), n("height"), context.resources.displayMetrics.density)
                AnchorProxies.set(activity, call.arg("id")!!, rect)
            }
            "unregisterAnchor" -> AnchorProxies.remove(call.arg("id")!!)
            else -> return result.notImplemented()
        }
        result.success(reply.takeUnless { it == Unit })
    }

    private fun <T> MethodCall.arg(key: String): T? = argument<T>(key)

    /** A card the app logs by id; one no longer in the list (expired, dismissed, another user) is skipped. */
    private fun card(call: MethodCall): ContentCard? = Herald.contentCards.value.firstOrNull { it.id == call.arg<String>("id") }
    private fun banner(call: MethodCall): Banner? = Herald.banners.value.firstOrNull { it.id == call.arg<String>("id") }

    private val inApp = InAppAnswers()

    private val delegate = InAppMessageDelegate { message ->
        val (decision, ask) = inApp.offer(message.id)
        if (ask) {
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
        decision
    }

    private fun answer(id: String, choice: String?) {
        if (inApp.reply(id, choice)) Herald.showNext()
    }

    // Push opens: the activity's launch intent and later ones.

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addOnNewIntentListener(this)
        AnchorProxies.reattach(binding.activity)
        Herald.handleNotificationIntent(binding.activity.intent)
    }

    override fun onNewIntent(intent: Intent): Boolean = Herald.handleNotificationIntent(intent)

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        binding = null
        activity = null
        AnchorProxies.detach() // don't hold the old activity's views; reattach puts them back
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        this.binding = binding
        activity = binding.activity
        binding.addOnNewIntentListener(this)
        AnchorProxies.reattach(binding.activity)
    }

    companion object {
        /** A window rect in dp as pixels: left, top, width, height. */
        internal fun pixels(x: Double, y: Double, width: Double, height: Double, density: Float): IntArray =
            doubleArrayOf(x, y, width, height).map { (it * density).roundToInt() }.toIntArray()

        internal fun options(m: Map<String, Any?>): HeraldOptions {
            var o = HeraldOptions()
            (m["deviceDataCollection"] as? String)?.let { o = o.copy(deviceDataCollection = DeviceDataCollection.valueOf(it.uppercase())) }
            (m["flushInterval"] as? Number)?.let { o = o.copy(flushIntervalSeconds = it.toLong()) }
            (m["flushAt"] as? Number)?.let { o = o.copy(flushAt = it.toInt()) }
            (m["foregroundSessionTimeout"] as? Number)?.let { o = o.copy(foregroundSessionTimeoutMinutes = minutes(it)) }
            (m["backgroundSessionTimeout"] as? Number)?.let { o = o.copy(backgroundSessionTimeoutMinutes = minutes(it)) }
            (m["inAppMinimumInterval"] as? Number)?.let { o = o.copy(inAppMinimumIntervalSeconds = it.toLong()) }
            (m["logLevel"] as? String)?.let { o = o.copy(logLevel = logLevel(it)) }
            (m["trackLifecycleEvents"] as? Boolean)?.let { o = o.copy(trackLifecycleEvents = it) }
            (m["trackDeepLinks"] as? Boolean)?.let { o = o.copy(trackDeepLinks = it) }
            (m["trackDeepLinkQuery"] as? Boolean)?.let { o = o.copy(trackDeepLinkQuery = it) }
            (m["trackExternalPushes"] as? Boolean)?.let { o = o.copy(trackExternalPushes = it) }
            return o
        }

        /** Seconds rounded up, as React Native does: flooring 1-59 s to 0 would end the session on every call. */
        private fun minutes(seconds: Number) = kotlin.math.ceil(seconds.toDouble() / 60).toLong()

        private fun logLevel(name: String) = when (name) {
            "none" -> LogLevel.NONE
            "error" -> LogLevel.ERROR
            "warning" -> LogLevel.WARN
            "info" -> LogLevel.INFO
            else -> LogLevel.DEBUG
        }

        /** Whole numbers become Long, as on iOS, so Dart gets an int on both platforms. */
        internal fun plain(v: Any?): Any? = when (v) {
            is Double -> if (v % 1.0 == 0.0 && kotlin.math.abs(v) <= 9.007199254740992E15) v.toLong() else v
            is Map<*, *> -> v.mapValues { plain(it.value) }
            is List<*> -> v.map(::plain)
            else -> v
        }

        internal fun bannerMap(b: Banner): Map<String, Any?> = mapOf(
            "id" to b.id,
            "placement" to b.placement,
            "title" to b.title,
            "body" to b.body,
            "cta" to b.cta,
            "imageUrl" to b.imageUrl,
            "url" to b.url,
            "expiresAt" to b.expiresAt,
            "decisionId" to b.decisionId,
        )

        internal fun cardMap(c: ContentCard): Map<String, Any?> = mapOf(
            "id" to c.id,
            "type" to c.type.name.lowercase(),
            "title" to c.title,
            "body" to c.body,
            "cta" to c.cta,
            "imageUrl" to c.imageUrl,
            "url" to c.url,
            "extras" to plain(c.extras),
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
            "videoPosterUrl" to c.videoPosterUrl,
            "videoAutoplay" to c.videoAutoplay,
            "credit" to c.credit?.let { mapOf("name" to it.name, "profileUrl" to it.profileUrl, "sourceUrl" to it.sourceUrl) },
        )
    }
}

/**
 * The Dart in-app handler answers asynchronously: the first offer of a message asks Dart and keeps the message
 * pending (LATER); the answer is stored and returned on the next offer (showNext). Main thread only.
 */
internal class InAppAnswers {
    private val answers = mutableMapOf<String, InAppDisplayDecision>()
    private val asking = mutableSetOf<String>()

    /** The decision for this offer, and whether to ask Dart now (not while it is already deciding). */
    fun offer(id: String): Pair<InAppDisplayDecision, Boolean> {
        answers.remove(id)?.let { return it to false }
        return InAppDisplayDecision.LATER to asking.add(id)
    }

    /** Records Dart's reply; true when the message should be offered again now. */
    fun reply(id: String, choice: String?): Boolean {
        asking.remove(id)
        answers[id] = when (choice) {
            "later" -> return false
            "discard" -> InAppDisplayDecision.DISCARD
            else -> InAppDisplayDecision.DISPLAY
        }
        return true
    }
}

/**
 * Invisible stand-ins for anchors that Flutter draws: laid over the window at the widget's rect, they never take
 * touches or TalkBack focus, and herald-ui's tooltip points at them through the native `registerAnchor`. Removing one
 * takes the anchor off screen. Main thread only.
 */
internal object AnchorProxies {
    private val views = mutableMapOf<String, View>()
    /** Each anchor's last rect, so a new activity (the engine survived) gets its stand-ins back. */
    private val bounds = mutableMapOf<String, IntArray>()

    /** [rect] in pixels from the Flutter view's top left: left, top, width, height. False when there is no activity yet. */
    fun set(activity: Activity?, id: String, rect: IntArray): Boolean {
        bounds[id] = rect
        if (activity == null) return false
        val decor = activity.window.decorView as ViewGroup
        val origin = flutterView(decor) ?: activity.findViewById(android.R.id.content)
        val at = IntArray(2).also(origin::getLocationInWindow)
        val params = params(rect, at[0], at[1])
        val view = views[id]?.takeIf { it.parent === decor }
        if (view != null) {
            view.layoutParams = params
        } else {
            drop(id) // left on another activity's window
            val proxy = View(activity).apply { importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO }
            decor.addView(proxy, params)
            views[id] = proxy
        }
        // Every update: a tooltip that waited while the anchor was off screen is offered again.
        Herald.registerAnchor(id, views.getValue(id))
        return true
    }

    fun remove(id: String) {
        bounds.remove(id)
        drop(id)
    }

    fun detach() = views.keys.toList().forEach(::drop)

    fun reattach(activity: Activity) {
        // After layout, so the Flutter view's place in the window is known.
        activity.window.decorView.post { bounds.toMap().forEach { (id, rect) -> set(activity, id, rect) } }
    }

    private fun drop(id: String) {
        views.remove(id)?.let { (it.parent as? ViewGroup)?.removeView(it) }
    }

    private fun flutterView(view: View): View? = view as? FlutterView
        ?: (view as? ViewGroup)?.let { g -> (0 until g.childCount).firstNotNullOfOrNull { flutterView(g.getChildAt(it)) } }

    /** On the decor view at the window's top left. LEFT, not START: START would put it at the right edge in a right-to-left layout. */
    fun params(rect: IntArray, originX: Int, originY: Int) = FrameLayout.LayoutParams(rect[2], rect[3]).apply {
        gravity = Gravity.TOP or Gravity.LEFT
        leftMargin = originX + rect[0]
        topMargin = originY + rect[1]
    }
}
