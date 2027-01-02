import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/advance_tile.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/loader.dart';
import '../widgets/save_bar.dart';
import '../widgets/screen_actions.dart';
import 'ask_advance_screen.dart';
import '../utils/language.dart';

/// The advances the signed-in employee asked for, one waiting at a time.
class MyAdvancesScreen extends StatefulWidget {
  const MyAdvancesScreen({super.key, required this.api});
  final Api api;

  @override
  State<MyAdvancesScreen> createState() => _MyAdvancesScreenState();
}

class _MyAdvancesScreenState extends State<MyAdvancesScreen> with ScreenActions {
  late Future<dynamic> _requests;

  @override
  void load() {
    _requests = widget.api.get('/me/advances');
  }

  @override
  Widget build(BuildContext context) => Loader(
    future: _requests,
    onRetry: () => setState(load),
    frame: _frame,
    builder: (data) {
      final requests = data as List;
      final isWaiting = requests.any((r) => r['answer'] == null);
      return _frame(
        requests.isEmpty
            ? Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  tr(
                    'तपाईंले अहिलेसम्म पेस्की माग्नुभएको छैन।',
                    'You have not asked for an advance yet.',
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final r in requests)
                    AdvanceTile(
                      r as Json,
                      api: widget.api,
                      actions: [
                        OutlinedButton(
                          style: dangerOutlined,
                          onPressed: busy
                              ? null
                              : () => run(
                                  tr(
                                    '${rupees(r['amount'] as num)} पेस्कीको माग फिर्ता लिने?',
                                    'Take back the request for ${rupees(r['amount'] as num)}?',
                                  ),
                                  tr('हो, फिर्ता', 'Yes, take it back'),
                                  () => widget.api.post('/me/advances/${r['id']}/withdraw'),
                                  danger: true,
                                ),
                          child: Text(tr('माग फिर्ता लिने', 'Take back request')),
                        ),
                      ],
                    ),
                ],
              ),
        bar: isWaiting
            ? null
            : SaveBar(
                label: tr('पेस्की माग्ने', 'Ask for an advance'),
                busy: busy,
                onPressed: () => open(AskAdvanceScreen(api: widget.api)),
              ),
      );
    },
  );

  Widget _frame(Widget body, {Widget? bar}) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('पेस्की', 'Advance'))),
    body: body,
    bottomNavigationBar: bar,
  );
}
