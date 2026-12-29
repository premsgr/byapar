import 'package:material_ui/material_ui.dart';

import '../utils/language.dart';

/// Shows a spinner, then the content, or the error with a retry button.
class Loader<T> extends StatelessWidget {
  const Loader({
    super.key,
    required this.future,
    required this.onRetry,
    required this.builder,
    this.frame,
  });

  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  /// Wraps the spinner and the error when [builder] makes a whole screen.
  final Widget Function(Widget body)? frame;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        const spinner = Center(child: CircularProgressIndicator());
        return frame?.call(spinner) ?? spinner;
      }
      if (snapshot.hasError) {
        final error = Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                Text('${snapshot.error}', textAlign: TextAlign.center),
                FilledButton(onPressed: onRetry, child: Text(tr('फेरि प्रयास', 'Try again'))),
              ],
            ),
          ),
        );
        return frame?.call(error) ?? error;
      }
      return builder(snapshot.data as T);
    },
  );
}
