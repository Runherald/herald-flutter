import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herald_flutter/herald_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('herald_flutter');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  Object? reply;

  Map<String, Object?> card(String id) => {
        'id': id,
        'type': 'classic',
        'title': 'Hi',
        'extras': {'k': 1},
        'categories': ['news'],
        'pinned': true,
        'dismissible': true,
        'createdAt': 1700000000000,
        'expiresAt': null,
        'viewed': false,
        'clicked': false,
        'dismissed': false,
      };

  setUp(() {
    calls.clear();
    reply = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Sends a native-to-Dart call and decodes Dart's reply.
  Future<Object?> fromNative(String method, Object? args) async {
    final data = await messenger.handlePlatformMessage(
      'herald_flutter',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      null,
    );
    return const StandardMethodCodec().decodeEnvelope(data!);
  }

  test('configure sends key, endpoint and only the options that are set', () async {
    await Herald.configure(
      appKey: 'k',
      endpoint: 'https://h.example',
      options: const HeraldOptions(logLevel: HeraldLogLevel.debug, flushInterval: Duration(seconds: 5)),
    );
    expect(calls.single.method, 'configure');
    expect(calls.single.arguments, {
      'appKey': 'k',
      'endpoint': 'https://h.example',
      'options': {'flushInterval': 5, 'logLevel': 'debug'},
    });
  });

  test('event, identity and attribute calls pass their arguments through', () async {
    await Herald.identify('u1', traits: {'plan': 'free'});
    await Herald.setUserToken(null);
    await Herald.reset();
    await Herald.track('opened', properties: {'n': 2}, schemaVersion: '1-0-0');
    await Herald.screen('Home');
    await Herald.trackPurchase(productId: 'p', price: 1.5, currency: 'usd', quantity: 2);
    await Herald.setAttribute('tags', ['a']);
    await Herald.setAttributes({'x': true});
    await Herald.setEmail('a@b.co');
    await Herald.setPhone('+15551234567');
    await Herald.flush();
    await Herald.setEnabled(false);
    await Herald.wipeData();
    await Herald.setPushToken('tok');
    await Herald.refreshContentCards();
    await Herald.showNext();
    expect(calls.map((c) => c.method), [
      'identify', 'setUserToken', 'reset', 'track', 'screen', 'trackPurchase', 'setAttribute', 'setAttributes',
      'setEmail', 'setPhone', 'flush', 'setEnabled', 'wipeData', 'setPushToken', 'refreshContentCards', 'showNext',
    ]);
    expect(calls[0].arguments, {'userId': 'u1', 'traits': {'plan': 'free'}});
    expect(calls[3].arguments, {'event': 'opened', 'properties': {'n': 2}, 'schemaVersion': '1-0-0'});
    expect(calls[5].arguments, {'productId': 'p', 'price': 1.5, 'currency': 'usd', 'quantity': 2, 'properties': {}});
    expect(calls[6].arguments, {'key': 'tags', 'value': ['a']});
    expect(calls[11].arguments, {'enabled': false});
  });

  test('getters return the native values', () async {
    reply = '7K3M-9QXA';
    expect(await Herald.heraldId, '7K3M-9QXA');
    reply = {'steps': 1};
    expect(await Herald.experience('onboarding_flow'), {'steps': 1});
    reply = null;
    expect(await Herald.experience('unknown'), null);
    reply = true;
    expect(await Herald.isEnabled, true);
    reply = null;
    expect(await Herald.isEnabled, false);
    expect(await Herald.requestPushAuthorization(), null);
  });

  test('content cards are decoded and logged by id', () async {
    reply = [card('c1')];
    final cards = await Herald.contentCards;
    expect(cards.single.id, 'c1');
    expect(cards.single.pinned, true);
    expect(cards.single.extras, {'k': 1});
    expect(cards.single.categories, ['news']);
    expect(cards.single.createdAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
    expect(cards.single.expiresAt, null);
    expect(cards.single.credit, null);
    await Herald.logImpression(cards.single);
    await Herald.logClick(cards.single);
    await Herald.logDismissal(cards.single);
    expect(calls.skip(1).map((c) => [c.method, c.arguments]), [
      ['logImpression', {'id': 'c1'}],
      ['logClick', {'id': 'c1'}],
      ['logDismissal', {'id': 'c1'}],
    ]);
  });

  test('a card carries its video poster and media credit', () async {
    reply = [
      {
        ...card('c3'),
        'videoUrl': 'https://v.example/a.mp4',
        'videoPosterUrl': 'https://i.example/a.jpg',
        'videoAutoplay': true,
        'credit': {'name': 'Ana', 'profileUrl': null, 'sourceUrl': 'https://s.example'},
      },
    ];
    final c = (await Herald.contentCards).single;
    expect([c.videoUrl, c.videoPosterUrl, c.videoAutoplay], ['https://v.example/a.mp4', 'https://i.example/a.jpg', true]);
    expect([c.credit!.name, c.credit!.profileUrl, c.credit!.sourceUrl], ['Ana', null, 'https://s.example']);
  });

  test('a banner is decoded, null without one, and logged by id', () async {
    reply = {'id': 'b1', 'placement': 'home_top', 'title': 'Spring sale', 'cta': 'Shop', 'expiresAt': 1700000000000};
    final banner = (await Herald.banner('home_top'))!;
    expect(calls.single.method, 'banner');
    expect(calls.single.arguments, {'placement': 'home_top'});
    expect([banner.id, banner.placement, banner.title, banner.cta, banner.body], ['b1', 'home_top', 'Spring sale', 'Shop', null]);
    expect(banner.expiresAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
    reply = null;
    expect(await Herald.banner('feed_top'), null);
    await Herald.logBannerImpression(banner);
    await Herald.logBannerClick(banner);
    expect(calls.skip(2).map((c) => [c.method, c.arguments]), [
      ['logBannerImpression', {'id': 'b1'}],
      ['logBannerClick', {'id': 'b1'}],
    ]);
  });

  test('native card changes reach the stream', () async {
    await Herald.configure(appKey: 'k', endpoint: 'https://h.example');
    final next = Herald.contentCardsStream.first;
    await fromNative('contentCardsChanged', [card('c2')]);
    expect((await next).single.id, 'c2');
  });

  test('the in-app handler answers the native delegate', () async {
    await Herald.setInAppMessageHandler((m) => m.priority > 1 ? InAppMessageDisplayChoice.discard : InAppMessageDisplayChoice.later);
    expect(calls.last.arguments, {'enabled': true});
    expect(await fromNative('shouldDisplayInAppMessage', {'id': 'm', 'type': 'modal', 'priority': 2}), 'discard');
    expect(await fromNative('shouldDisplayInAppMessage', {'id': 'm', 'type': 'modal', 'priority': 0}), 'later');

    await Herald.setInAppMessageHandler(null);
    expect(calls.last.arguments, {'enabled': false});
    expect(await fromNative('shouldDisplayInAppMessage', {'id': 'm', 'type': 'modal'}), 'display');
  });

  testWidgets('HeraldAnchor sends its rect once per move and unregisters on dispose', (tester) async {
    Widget at(double top) => Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(children: [
            Positioned(left: 12, top: top, width: 96, height: 44, child: const HeraldAnchor(id: 'log-workout', child: SizedBox())),
          ]),
        );
    reply = true; // placed
    await tester.pumpWidget(at(340));
    await tester.pump(); // a second frame with nothing moved sends nothing
    expect(calls.map((c) => [c.method, c.arguments]), [
      ['registerAnchor', {'id': 'log-workout', 'x': 12.0, 'y': 340.0, 'width': 96.0, 'height': 44.0}],
    ]);
    await tester.pumpWidget(at(100));
    await tester.pump();
    expect(calls.last.arguments, {'id': 'log-workout', 'x': 12.0, 'y': 100.0, 'width': 96.0, 'height': 44.0});
    await tester.pumpWidget(const SizedBox());
    expect([calls.last.method, calls.last.arguments], ['unregisterAnchor', {'id': 'log-workout'}]);
    expect(calls.length, 3);
  });

  testWidgets('HeraldAnchor sends again when native could not place it', (tester) async {
    reply = false; // no activity or window yet
    final anchor = Directionality(
      textDirection: TextDirection.ltr,
      child: const Center(child: SizedBox(width: 10, height: 10, child: HeraldAnchor(id: 'a', child: SizedBox()))),
    );
    // idle() lets the channel's answer arrive; scheduleFrame() stands in for the app's next frame.
    Future<void> nextFrame() async {
      await tester.idle();
      tester.binding.scheduleFrame();
      await tester.pump();
    }

    await tester.pumpWidget(anchor);
    await nextFrame();
    expect(calls.length, 2); // native answered false: sent again on the next frame
    reply = true;
    await nextFrame();
    await nextFrame();
    await nextFrame();
    expect(calls.length, 3); // placed: not sent again
  });
}
