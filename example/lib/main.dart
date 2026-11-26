import 'package:herald_flutter/herald_flutter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Herald.configure(
    appKey: 'YOUR_APP_KEY',
    endpoint: 'https://YOUR_HERALD_HOST',
    options: const HeraldOptions(logLevel: HeraldLogLevel.debug),
  );
  Herald.setInAppMessageHandler((message) => InAppMessageDisplayChoice.display);
  runApp(const MaterialApp(home: HomePage()));
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<ContentCard> _cards = [];
  String? _supportId;

  @override
  void initState() {
    super.initState();
    Herald.contentCardsStream.listen(_show);
    Herald.contentCards.then(_show);
  }

  void _show(List<ContentCard> cards) {
    for (final card in cards.where((c) => !c.viewed)) {
      Herald.logImpression(card);
    }
    setState(() => _cards = cards);
  }

  Future<void> _signIn() async {
    await Herald.identify('demo-user', traits: {'plan': 'free'});
    final id = await Herald.heraldId;
    setState(() => _supportId = id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Herald')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton(onPressed: _signIn, child: const Text('Identify demo-user')),
          OutlinedButton(onPressed: () => Herald.track('example_tapped'), child: const Text('Track an event')),
          OutlinedButton(onPressed: Herald.requestPushAuthorization, child: const Text('Allow notifications')),
          OutlinedButton(onPressed: Herald.refreshContentCards, child: const Text('Refresh cards')),
          OutlinedButton(onPressed: Herald.reset, child: const Text('Sign out')),
          Text('Support ID: ${_supportId ?? 'none yet'}'),
          const SizedBox(height: 16),
          for (final card in _cards)
            Card(
              child: ListTile(
                title: Text(card.title ?? ''),
                subtitle: Text(card.body ?? ''),
                onTap: () => Herald.logClick(card),
                trailing: card.dismissible
                    ? IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Dismiss',
                        onPressed: () => Herald.logDismissal(card),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
