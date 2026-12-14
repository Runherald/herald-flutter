/// Herald for Flutter: a thin wrapper over the native Herald iOS and Android SDKs.
///
/// Every call goes to the native SDK, which queues it and runs it in order. Calls throw a [PlatformException] only
/// for the cases listed in README.md ("Errors").
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Which device data tiers are sent.
enum DeviceDataCollection { standard, minimal }

/// Lowest level the native SDK logs.
enum HeraldLogLevel { none, error, warning, info, debug }

/// What to do with an in-app message that is about to show.
enum InAppMessageDisplayChoice { display, later, discard }

/// Settings for [Herald.configure]. A null field keeps the native SDK's default.
class HeraldOptions {
  const HeraldOptions({
    this.deviceDataCollection,
    this.flushInterval,
    this.flushAt,
    this.foregroundSessionTimeout,
    this.backgroundSessionTimeout,
    this.inAppMinimumInterval,
    this.logLevel,
    this.trackLifecycleEvents,
    this.trackDeepLinks,
    this.trackDeepLinkQuery,
    this.trackExternalPushes,
    this.crashReports,
  });

  final DeviceDataCollection? deviceDataCollection;
  final Duration? flushInterval;
  final int? flushAt;

  /// Android rounds session timeouts up to whole minutes.
  final Duration? foregroundSessionTimeout;
  final Duration? backgroundSessionTimeout;
  final Duration? inAppMinimumInterval;
  final HeraldLogLevel? logLevel;
  final bool? trackLifecycleEvents;
  final bool? trackDeepLinks;
  final bool? trackDeepLinkQuery;
  final bool? trackExternalPushes;

  /// iOS only (MetricKit crash and hang reports). Ignored on Android.
  final bool? crashReports;

  Map<String, Object?> toMap() => {
        'deviceDataCollection': deviceDataCollection?.name,
        'flushInterval': flushInterval?.inSeconds,
        'flushAt': flushAt,
        'foregroundSessionTimeout': foregroundSessionTimeout?.inSeconds,
        'backgroundSessionTimeout': backgroundSessionTimeout?.inSeconds,
        'inAppMinimumInterval': inAppMinimumInterval?.inSeconds,
        'logLevel': logLevel?.name,
        'trackLifecycleEvents': trackLifecycleEvents,
        'trackDeepLinks': trackDeepLinks,
        'trackDeepLinkQuery': trackDeepLinkQuery,
        'trackExternalPushes': trackExternalPushes,
        'crashReports': crashReports,
      }..removeWhere((_, v) => v == null);
}

/// A content card, as the native SDK holds it.
class ContentCard {
  ContentCard.fromMap(Map<Object?, Object?> m)
      : id = m['id'] as String,
        type = m['type'] as String,
        title = m['title'] as String?,
        body = m['body'] as String?,
        cta = m['cta'] as String?,
        imageUrl = m['imageUrl'] as String?,
        url = m['url'] as String?,
        extras = Map<String, Object?>.from((m['extras'] as Map?) ?? const {}),
        pinned = m['pinned'] as bool? ?? false,
        dismissible = m['dismissible'] as bool? ?? false,
        categories = List<String>.from((m['categories'] as List?) ?? const []),
        createdAt = DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
        expiresAt = m['expiresAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['expiresAt'] as int),
        viewed = m['viewed'] as bool? ?? false,
        clicked = m['clicked'] as bool? ?? false,
        dismissed = m['dismissed'] as bool? ?? false,
        decisionId = m['decisionId'] as String?,
        videoUrl = m['videoUrl'] as String?,
        videoPosterUrl = m['videoPosterUrl'] as String?,
        videoAutoplay = m['videoAutoplay'] as bool? ?? false,
        credit = m['credit'] == null ? null : MediaCredit.fromMap(m['credit'] as Map<Object?, Object?>);

  final String id;

  /// `classic`, `captioned_image` or `image_only`.
  final String type;
  final String? title, body, cta, imageUrl, url;
  final Map<String, Object?> extras;
  final bool pinned, dismissible;
  final List<String> categories;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final bool viewed, clicked, dismissed;
  final String? decisionId;
  final String? videoUrl, videoPosterUrl;
  final bool videoAutoplay;

  /// Attribution for a stock photo or video; show it with the media.
  final MediaCredit? credit;
}

/// Who made a stock photo or video, and where it came from.
class MediaCredit {
  MediaCredit.fromMap(Map<Object?, Object?> m)
      : name = m['name'] as String,
        profileUrl = m['profileUrl'] as String?,
        sourceUrl = m['sourceUrl'] as String?;

  final String name;
  final String? profileUrl, sourceUrl;
}

/// The banner Herald picked for this person in one placement (Settings › Placements in the console).
class Banner {
  Banner.fromMap(Map<Object?, Object?> m)
      : id = m['id'] as String,
        placement = m['placement'] as String,
        title = m['title'] as String?,
        body = m['body'] as String?,
        cta = m['cta'] as String?,
        imageUrl = m['imageUrl'] as String?,
        url = m['url'] as String?,
        expiresAt = m['expiresAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['expiresAt'] as int),
        decisionId = m['decisionId'] as String?;

  final String id;

  /// The placement key, such as `home_top`.
  final String placement;
  final String? title, body, cta, imageUrl, url;
  final DateTime? expiresAt;
  final String? decisionId;
}

/// An in-app message about to show, passed to the handler set with [Herald.setInAppMessageHandler].
/// The native presenter draws it; this is what you need to decide.
class InAppMessage {
  InAppMessage.fromMap(Map<Object?, Object?> m)
      : id = m['id'] as String,
        type = m['type'] as String,
        priority = m['priority'] as int? ?? 0,
        header = m['header'] as String?,
        body = m['body'] as String?,
        imageUrl = m['imageUrl'] as String?,
        decisionId = m['decisionId'] as String?;

  final String id;

  /// `slideup`, `modal`, `full`, `html`, `survey`, `screens` or `tooltip`.
  final String type;
  final int priority;
  final String? header, body, imageUrl, decisionId;
}

/// Decides whether a triggered in-app message shows now, later or never.
typedef InAppMessageHandler = FutureOr<InAppMessageDisplayChoice> Function(InAppMessage message);

/// The Herald SDK. All members are static; names match the native SDKs.
class Herald {
  Herald._();

  static const MethodChannel _channel = MethodChannel('herald_flutter');

  static final StreamController<List<ContentCard>> _cards = StreamController<List<ContentCard>>.broadcast();
  static InAppMessageHandler? _inAppHandler;
  static bool _listening = false;

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'contentCardsChanged':
          _cards.add(_cardList(call.arguments));
          return null;
        case 'shouldDisplayInAppMessage':
          final handler = _inAppHandler;
          if (handler == null) return InAppMessageDisplayChoice.display.name;
          final choice = await handler(InAppMessage.fromMap(call.arguments as Map<Object?, Object?>));
          return choice.name;
      }
      return null;
    });
  }

  static List<ContentCard> _cardList(Object? raw) =>
      [for (final m in (raw as List? ?? const [])) ContentCard.fromMap(m as Map<Object?, Object?>)];

  static Future<void> _call(String method, [Map<String, Object?>? args]) => _channel.invokeMethod<void>(method, args);

  // Setup

  /// Starts the SDK and installs the native default in-app message views. Call once, early in `main()`.
  /// On Android, also call `Herald.configure` from your `Application.onCreate` (see README) so the SDK sees the
  /// first activity and a launching push tap; this call, options included, is then ignored there.
  /// Throws a [PlatformException] on iOS when [endpoint] isn't a URL.
  static Future<void> configure({
    required String appKey,
    required String endpoint,
    HeraldOptions options = const HeraldOptions(),
  }) {
    _listen();
    return _call('configure', {'appKey': appKey, 'endpoint': endpoint, 'options': options.toMap()});
  }

  // Identity

  static Future<void> identify(String userId, {Map<String, Object?> traits = const {}}) =>
      _call('identify', {'userId': userId, 'traits': traits});

  static Future<void> setUserToken(String? token) => _call('setUserToken', {'token': token});

  static Future<void> reset() => _call('reset');

  /// The identified person's User ID (`XXXX-XXXX`), for a "Support ID" line. Null until known.
  static Future<String?> get heraldId => _channel.invokeMethod<String>('heraldId');

  /// The person's value for an experience (for example `onboarding_flow`) from the last sync, or null: before
  /// the first sync, for an unknown key. Keep your own default then. Reading a
  /// value reports `experience_viewed` once per session.
  static Future<Map<String, Object?>?> experience(String key) async =>
      (await _channel.invokeMethod<Map<Object?, Object?>>('experience', {'key': key}))?.cast<String, Object?>();

  // Events and attributes

  static Future<void> track(String event, {Map<String, Object?> properties = const {}, String? schemaVersion}) =>
      _call('track', {'event': event, 'properties': properties, 'schemaVersion': schemaVersion});

  static Future<void> screen(String name, {Map<String, Object?> properties = const {}}) =>
      _call('screen', {'name': name, 'properties': properties});

  static Future<void> trackPurchase({
    required String productId,
    required double price,
    required String currency,
    int quantity = 1,
    Map<String, Object?> properties = const {},
  }) =>
      _call('trackPurchase', {
        'productId': productId,
        'price': price,
        'currency': currency,
        'quantity': quantity,
        'properties': properties,
      });

  /// Value: String, num, bool, null or a List of String.
  static Future<void> setAttribute(String key, Object? value) => _call('setAttribute', {'key': key, 'value': value});

  static Future<void> setAttributes(Map<String, Object?> attributes) =>
      _call('setAttributes', {'attributes': attributes});

  static Future<void> setEmail(String? email) => _call('setEmail', {'email': email});

  /// E.164, for example `+15551234567`.
  static Future<void> setPhone(String? phone) => _call('setPhone', {'phone': phone});

  // Data control

  static Future<void> flush() => _call('flush');

  static Future<void> setEnabled(bool enabled) => _call('setEnabled', {'enabled': enabled});

  static Future<bool> get isEnabled async => await _channel.invokeMethod<bool>('isEnabled') ?? false;

  static Future<void> wipeData() => _call('wipeData');

  // Push

  /// Asks for notification permission and records the push subscription. iOS returns whether it was granted;
  /// Android returns null (the native SDK reads the answer when the prompt closes). iOS waits for the answer.
  /// Throws a [PlatformException] on Android when no activity is attached.
  static Future<bool?> requestPushAuthorization() => _channel.invokeMethod<bool>('requestPushAuthorization');

  /// Only when another plugin owns push registration: an FCM token on Android, the APNs token as hex on iOS.
  /// The plugin forwards tokens itself otherwise (see README). Throws a [PlatformException] on iOS for a token
  /// that isn't hex.
  static Future<void> setPushToken(String token) => _call('setPushToken', {'token': token});

  // Content cards

  /// The current cards, unexpired and not dismissed, in server order.
  static Future<List<ContentCard>> get contentCards async =>
      _cardList(await _channel.invokeMethod<List<Object?>>('contentCards'));

  /// Every change to the cards. Call [configure] first.
  static Stream<List<ContentCard>> get contentCardsStream => _cards.stream;

  static Future<void> refreshContentCards() => _call('refreshContentCards');

  static Future<void> logImpression(ContentCard card) => _call('logImpression', {'id': card.id});

  static Future<void> logClick(ContentCard card) => _call('logClick', {'id': card.id});

  static Future<void> logDismissal(ContentCard card) => _call('logDismissal', {'id': card.id});

  // Banners

  /// The banner for [placement] (such as `home_top`), or null when there is none for this person. Draw it yourself;
  /// report what happened with [logBannerImpression] (once per showing) and [logBannerClick].
  static Future<Banner?> banner(String placement) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('banner', {'placement': placement});
    return raw == null ? null : Banner.fromMap(raw);
  }

  static Future<void> logBannerImpression(Banner banner) => _call('logBannerImpression', {'id': banner.id});

  static Future<void> logBannerClick(Banner banner) => _call('logBannerClick', {'id': banner.id});

  // In-app messages

  /// Asked before each in-app message shows; null removes it (every message shows). The native SDK keeps the
  /// message pending while the handler runs; `display` shows it, `later` keeps it pending, `discard` drops this
  /// occurrence.
  static Future<void> setInAppMessageHandler(InAppMessageHandler? handler) {
    _listen();
    _inAppHandler = handler;
    return _call('setInAppMessageHandler', {'enabled': handler != null});
  }

  /// Offers the highest-priority pending message now, ignoring the minimum interval.
  static Future<void> showNext() => _call('showNext');
}

/// Marks [child] as the anchor [id] that tooltip messages point at (for example `'log-workout'`). While it is
/// mounted, the native SDK keeps an invisible stand-in that never takes touches over the app at [child]'s rect;
/// after each frame the rect is checked and sent again only when it moved. Dispose removes the anchor. Use each id
/// once on screen, and only on the visible route: a route covered by another one stays mounted, and so does its anchor.
class HeraldAnchor extends StatefulWidget {
  const HeraldAnchor({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<HeraldAnchor> createState() => _HeraldAnchorState();
}

class _HeraldAnchorState extends State<HeraldAnchor> {
  Rect? _sent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_check);
  }

  // Runs once per drawn frame (it doesn't ask for frames): a scroll or animation moves the stand-in along.
  void _check(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      // Logical pixels from the top left of the Flutter view: iOS points; Android multiplies by the density.
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect != _sent) {
        _sent = rect;
        Herald._channel.invokeMethod<bool>('registerAnchor', {
          'id': widget.id,
          'x': rect.left,
          'y': rect.top,
          'width': rect.width,
          'height': rect.height,
        }).then((placed) {
          // Not placed (no activity or window yet): send it again after the next frame.
          if (placed != true && _sent == rect) _sent = null;
        }, onError: (Object _) {}); // no plugin, as in an app's own widget tests
      }
    }
    WidgetsBinding.instance.addPostFrameCallback(_check);
  }

  @override
  void didUpdateWidget(HeraldAnchor old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    Herald._call('unregisterAnchor', {'id': old.id}).catchError((Object _) {});
    _sent = null;
  }

  @override
  void dispose() {
    Herald._call('unregisterAnchor', {'id': widget.id}).catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
