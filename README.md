# herald_flutter

Flutter plugin for [Herald](https://runherald.com). A thin wrapper over the native SDKs: iOS
[herald-ios](https://github.com/Runherald/herald-ios) (Swift Package Manager) and Android
[herald-android](https://github.com/Runherald/herald-android) (JitPack), version 0.8.0. Every call goes to the native
SDK, which queues it and runs it in order (see Errors below for the calls that can throw). Guide: https://heraldsdk.com/docs/overview/install-flutter.

## Requirements

- Flutter 3.50 or later (Dart 3.14), with Swift Package Manager on for iOS (`flutter config --enable-swift-package-manager`).
  herald-ios ships no CocoaPods spec, so the plugin has no podspec.
- iOS 16 (set the Runner's deployment target to 16.0). Android 8.0, API 26 (`minSdk = 26`).
- Android: your `MainActivity` extends `FlutterFragmentActivity` (Herald's in-app views need a `ComponentActivity`).

## Install

```sh
flutter pub add herald_flutter
```

Android: add JitPack to `android/build.gradle.kts`:

```kotlin
allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://jitpack.io") }
    }
}
```

and start the SDK from your `Application` class, so it sees the first activity. A Dart `configure` runs after that
activity has started, so a Dart-only start loses the push tap that launched the app, and the session and in-app
messages wait until the app next comes to the foreground.

On Android the native call wins: the Dart `Herald.configure` is then ignored, **options included** (one warning in
logcat). Put the same options in the Kotlin call as in Dart:

```kotlin
class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        Herald.configure(
            this, "YOUR_APP_KEY", "https://YOUR_HERALD_HOST",
            HeraldOptions(deviceDataCollection = DeviceDataCollection.MINIMAL, logLevel = LogLevel.DEBUG),
        )
    }
}
```

iOS: set the notification center's delegate to your `FlutterAppDelegate`, so push taps reach the plugin:

```swift
UNUserNotificationCenter.current().delegate = self   // in application(_:didFinishLaunchingWithOptions:)
```

Add the Push Notifications capability, and the Remote notifications background mode for sync pushes.

## Use

```dart
import 'package:herald_flutter/herald_flutter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Herald.configure(appKey: 'YOUR_APP_KEY', endpoint: 'https://YOUR_HERALD_HOST');
  runApp(const MyApp());
}

await Herald.identify('user-123', traits: {'plan': 'free'});
await Herald.setUserToken(tokenFromYourBackend);
await Herald.track('lesson_completed', properties: {'minutes': 12});
await Herald.requestPushAuthorization();
Herald.contentCardsStream.listen((cards) { /* draw them; call logImpression / logClick / logDismissal */ });
Herald.setInAppMessageHandler((message) => InAppMessageDisplayChoice.display);
```

The API mirrors the native names: `configure`, `identify`, `setUserToken`, `reset`, `heraldId`, `experience` (needs the native SDKs 0.7.0), `track`, `screen`,
`trackPurchase`, `setAttribute`, `setAttributes`, `setEmail`, `setPhone`, `flush`, `setEnabled`, `isEnabled`,
`wipeData`, `requestPushAuthorization`, `setPushToken`, `contentCards`, `contentCardsStream`, `refreshContentCards`,
`logImpression`, `logClick`, `logDismissal`, `setInAppMessageHandler`, `showNext`, and a `HeraldAnchor(id:, child:)`
widget for tooltip anchors.

What the plugin does on its own:

- Installs the native default in-app message views on `configure`; messages are drawn natively.
- Push: on iOS it forwards the APNs token, push taps and sync pushes from the app delegate, and shows a Herald push
  that arrives while the app is open as a banner (other notifications are left to your other plugins). On Android it brings in
  `herald-fcm`, whose messaging service registers the FCM token and shows Herald pushes (the app needs Firebase set up
  with `google-services.json`), and it passes the activity's launch and new intents to
  `Herald.handleNotificationIntent`. If another plugin owns push (for example `firebase_messaging`), pass its token to
  `Herald.setPushToken`, and see the Android quickstart for apps with their own `FirebaseMessagingService`.
- Deep links from pushes, cards and messages open through the system, so your app's own deep link handling gets them.

Not wrapped (call the native SDK from Swift or Kotlin): Live Activities, push stories, geofences, subscriptions,
consent, location, external pushes, custom in-app presenters and themes, the native card feed views.

The in-app handler runs in Dart, so the native SDK keeps the message pending while it decides, then shows it
(`display`), keeps it pending (`later`) or drops this occurrence (`discard`). If a higher-priority message is waiting
too, the native SDK offers that one first.

`HeraldAnchor` checks its rect after each frame and, when it moved, the plugin lays an invisible view that never takes
touches over the window at that rect and registers it with the native `registerAnchor`; dispose removes it.

## Errors

Calls return once the native SDK has queued them. They throw a `PlatformException` only here:

- iOS `configure` when `endpoint` isn't a URL, and iOS `setPushToken` when the token isn't hex (`bad_args`).
  Android accepts both strings and the native SDK logs a bad value.
- Android `requestPushAuthorization` when no activity is attached (`no_activity`). On iOS it waits for the answer to
  the permission prompt.

Card `extras` numbers: whole numbers arrive as `int` and others as `double` on both platforms.

## Develop

```bash
flutter test          # Dart API against a mocked method channel
flutter analyze
cd example && flutter build apk --debug && flutter build ios --no-codesign --debug
(cd example/android && ./gradlew :herald_flutter:testDebugUnitTest)   # Kotlin tests (after a build)
(cd example/ios && xcodebuild test -workspace Runner.xcworkspace -scheme Runner \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:RunnerTests)   # Swift tests
```
