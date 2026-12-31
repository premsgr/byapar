import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import 'employee_avatar.dart';

/// An advance an employee asked for and what came of it. The owner's list also has the name.
class AdvanceTile extends StatelessWidget {
  const AdvanceTile(this.request, {super.key, required this.api, this.actions = const []});

  final Api api;

  final Json request;

  /// Shown while it waits for an answer.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = request['name'] as String?;
    final isMine = name == null;
    final given = request['given'] as num?;
    final givenSince = (request['givenSince'] ?? 0) as num;
    final isWaiting = request['answer'] == null;
    final answer = switch (request['answer']) {
      null => isMine ? tr('जवाफ आएको छैन', 'No answer yet') : null,
      'given' => tr(
        '${isMine ? 'पाएको' : 'दिएको'} ${rupees(given!)}',
        '${isMine ? 'Received' : 'Given'} ${rupees(given)}',
      ),
      'declined' =>
        isMine
            ? tr('मालिकले अहिले मिल्दैन भन्नुभयो', 'The owner said not now')
            : tr('मिल्दैन भनेको', 'Declined'),
      'withdrawn' => tr('फिर्ता लिएको', 'Taken back'),
      _ => tr('दिएको पेस्की रद्द भयो', 'The advance was cancelled'),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            if (name != null)
              Row(
                spacing: 12,
                children: [
                  EmployeeAvatar(api: api, employee: request),
                  Expanded(child: Text(name, style: text.titleLarge)),
                ],
              ),
            Text(
              tr(
                '${rupees(request['amount'] as num)} मागेको',
                'Asked for ${rupees(request['amount'] as num)}',
              ),
              style: text.titleLarge,
            ),
            Text(dayLabel(fromApiDate(request['askedOn'] as String)), style: text.titleMedium),
            if (request['note'] != '') Text(request['note'] as String, style: text.titleMedium),
            if (answer != null)
              Text(answer, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (isWaiting && givenSince > 0)
              Text(
                tr(
                  'त्यो दिनदेखि ${rupees(givenSince)} पेस्की दिइसक्नुभयो।',
                  'You have already given ${rupees(givenSince)} in advances since that day.',
                ),
                style: text.titleMedium?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            if (isWaiting && actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: actions,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
