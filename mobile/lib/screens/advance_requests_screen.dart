import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/advance_tile.dart';
import '../widgets/backdrop_scaffold.dart';
import '../widgets/dialogs.dart';
import '../widgets/loader.dart';
import '../widgets/screen_actions.dart';
import '../utils/language.dart';

/// The advances employees asked for, for the owner to give or refuse.
class AdvanceRequestsScreen extends StatefulWidget {
  const AdvanceRequestsScreen({super.key, required this.api});
  final Api api;

  @override
  State<AdvanceRequestsScreen> createState() => _AdvanceRequestsScreenState();
}

class _AdvanceRequestsScreenState extends State<AdvanceRequestsScreen> with ScreenActions {
  late Future<dynamic> _requests;

  @override
  void load() {
    _requests = widget.api.get('/advance-requests');
  }

  Future<void> _giveLess(Json request) async {
    final asked = (request['amount'] as num).toDouble();
    final amount = await askNumber(
      context,
      tr(
        '${request['name']}: कति पेस्की दिनुभयो?',
        '${request['name']}: how much advance did you give?',
      ),
      initial: asked,
      max: asked,
    );
    if (amount == null || amount == 0 || !mounted) return;
    await _give(request, amount);
  }

  Future<void> _give(Json request, num amount) => run(
    tr(
      '${request['name']}\nपेस्की ${rupees(amount)}',
      '${request['name']}\nAdvance ${rupees(amount)}',
    ),
    tr('हो, दिएँ', 'Yes, given'),
    () => widget.api.post('/advance-requests/${request['id']}/give', {'amount': amount}),
  );

  Future<void> _decline(Json request) => run(
    tr(
      '${request['name']}\n${rupees(request['amount'] as num)} पेस्की मिल्दैन भन्ने?',
      '${request['name']}\nDecline the advance of ${rupees(request['amount'] as num)}?',
    ),
    tr('हो, मिल्दैन', 'Yes, decline'),
    () => widget.api.post('/advance-requests/${request['id']}/decline'),
    danger: true,
  );

  @override
  Widget build(BuildContext context) => BackdropScaffold(
    appBar: AppBar(title: Text(tr('पेस्कीको माग', 'Advance requests'))),
    body: Loader(
      future: _requests,
      onRetry: () => setState(load),
      builder: (data) => (data as List).isEmpty
          ? Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                tr(
                  'कसैले पेस्की मागेको छैन। कामदारले आफ्नो एपबाट मागेपछि यहाँ देखिन्छ।',
                  'Nobody has asked for an advance. Requests that employees send from their app appear here.',
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final r in data)
                  AdvanceTile(
                    r as Json,
                    api: widget.api,
                    actions: [
                      FilledButton(
                        onPressed: busy ? null : () => _give(r, r['amount'] as num),
                        child: Text(tr('पैसा दिएँ', 'Money given')),
                      ),
                      OutlinedButton(
                        onPressed: busy ? null : () => _giveLess(r),
                        child: Text(tr('कम दिएँ', 'Gave less')),
                      ),
                      OutlinedButton(
                        style: dangerOutlined,
                        onPressed: busy ? null : () => _decline(r),
                        child: Text(tr('मिल्दैन', 'Decline')),
                      ),
                    ],
                  ),
              ],
            ),
    ),
  );
}
