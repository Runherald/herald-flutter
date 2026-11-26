# herald_flutter

Flutter plugin for Herald. A thin wrapper over the native SDKs: iOS
[herald-ios](https://github.com/ender1311/herald-ios) (Swift Package Manager) and Android
[herald-android](https://github.com/ender1311/herald-android) (JitPack), version 0.6.0. Every call goes to the native
SDK, which queues it, runs it in order and never throws. Guide: https://heraldsdk.com/docs/overview/install-flutter.

## Requirements

- Flutter 3.24 or later with Swift Package Manager on for iOS (`flutter config --enable-swift-package-manager`).
  herald-ios ships no CocoaPods spec, so the plugin has no podspec.
- iOS 16 (set the Runner's deployment target to 16.0). Android 8.0, API 26 (`minSdk = 26`).
- Android: your `MainActivity` extends `FlutterFragmentActivity` (Herald's in-app views need a `ComponentActivity`).

## Install

Until it is on pub.dev, depend on it from git:

```yaml
dependencies:
  herald_flutter:
    git:
      url: https://github.com/ender1311/herald.git
      path: sdks/flutter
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

and start the SDK from your `Application` class, so it sees the first activity (a Dart `configure` runs after it
has started; the session and in-app messages would wait for the next time the app comes to the foreground). The Dart
`Herald.configure` call is then ignored on Android, with a warning in the log:

```kotlin
class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        Herald.configure(this, "YOUR_APP_KEY", "https://YOUR_HERALD_HOST")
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

The API mirrors the native names: `configure`, `identify`, `setUserToken`, `reset`, `heraldId`, `track`, `screen`,
`trackPurchase`, `setAttribute`, `setAttributes`, `setEmail`, `setPhone`, `flush`, `setEnabled`, `isEnabled`,
`wipeData`, `requestPushAuthorization`, `setPushToken`, `contentCards`, `contentCardsStream`, `refreshContentCards`,
`logImpression`, `logClick`, `logDismissal`, `setInAppMessageHandler`, `showNext`.

What the plugin does on its own:

- Installs the native default in-app message views on `configure`; messages are drawn natively.
- Push: on iOS it forwards the APNs token, push taps and sync pushes from the app delegate. On Android it brings in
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

## Develop

```bash
flutter test          # Dart API against a mocked method channel
flutter analyze
cd example && flutter build apk --debug && flutter build ios --no-codesign --debug
```
