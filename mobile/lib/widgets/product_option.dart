import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/language.dart';
import '../utils/letters.dart';

/// Adds a kind or a colour, or changes [option]. Gives back the saved one, or null when closed.
Future<Json?> askProductOption(
  BuildContext context, {
  required Api api,
  required String type,
  required List<dynamic> all,
  Json? option,
  String name = '',
}) => showDialog<Json>(
  context: context,
  builder: (_) => _OptionDialog(api: api, type: type, all: all, option: option, name: name),
);

class _OptionDialog extends StatefulWidget {
  const _OptionDialog({
    required this.api,
    required this.type,
    required this.all,
    required this.option,
    required this.name,
  });
  final Api api;
  final String type;
  final List<dynamic> all;
  final Json? option;
  final String name;

  @override
  State<_OptionDialog> createState() => _OptionDialogState();
}

class _OptionDialogState extends State<_OptionDialog> {
  late final _isKind = widget.type == 'kind';
  late final _name = TextEditingController(text: widget.option?['name'] as String? ?? widget.name);
  late final _letters = TextEditingController(
    text: widget.option?['letters'] as String? ?? _suggested,
  );

  /// Once he types letters himself, the name no longer changes them.
  late bool _typedLetters = widget.option != null;
  Object? _error;
  bool _busy = false;

  String get _suggested => suggestLetters(_name.text, {
    for (final o in widget.all)
      if (o['type'] == widget.type) o['letters'] as String,
  }, isKind: _isKind);

  @override
  void dispose() {
    _name.dispose();
    _letters.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final letters = _letters.text.trim().toUpperCase();
    final isRight = RegExp(_isKind ? r'^[A-Z]{2,3}$' : r'^[A-Z]{1,2}$').hasMatch(letters);
    if (name.isEmpty || !isRight) {
      return setState(
        () => _error = name.isEmpty
            ? tr('नाम लेख्नुहोस्', 'Enter the name')
            : _isKind
            ? tr('कोड अंग्रेजी २ वा ३ अक्षरको हुन्छ', 'The code is 2 or 3 English letters')
            : tr('कोड अंग्रेजी १ वा २ अक्षरको हुन्छ', 'The code is 1 or 2 English letters'),
      );
    }
    setState(() => _busy = true);
    try {
      final body = {'type': widget.type, 'name': name, 'letters': letters};
      final id = widget.option?['id'];
      final saved = id == null
          ? await widget.api.post('/product-options', body)
          : await widget.api.put('/product-options/$id', body);
      if (mounted) Navigator.pop(context, saved as Json);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(switch ((widget.option == null, _isKind)) {
      (true, true) => tr('नयाँ किसिम', 'New kind'),
      (true, false) => tr('नयाँ रङ', 'New colour'),
      (false, true) => tr('किसिम सच्याउने', 'Edit kind'),
      (false, false) => tr('रङ सच्याउने', 'Edit colour'),
    }),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 50,
          onChanged: (_) {
            if (!_typedLetters) _letters.text = _suggested;
          },
          decoration: InputDecoration(
            labelText: tr('नाम', 'Name'),
            helperText: _isKind
                ? tr('जस्तै: बेन्च', 'For example: Bench')
                : tr('जस्तै: रातो', 'For example: Red'),
            counterText: '',
          ),
        ),
        TextField(
          controller: _letters,
          maxLength: _isKind ? 3 : 2,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => _typedLetters = true,
          decoration: InputDecoration(
            labelText: tr('कोडका अक्षर', 'Letters in the code'),
            helperText: tr(
              'आफैं बन्छ, चाहे फेर्न मिल्छ। पहिले बनेका कोड फेरिँदैनन्।',
              'Made for you, but you can change them. Codes already given stay the same.',
            ),
            errorText: _error?.toString(),
            errorMaxLines: 3,
            counterText: '',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(tr('बन्द', 'Close')),
      ),
      FilledButton(onPressed: _busy ? null : _save, child: Text(tr('सेभ गर्नुहोस्', 'Save'))),
    ],
  );
}

/// Chooses a kind or a colour by searching for it, or adds a new one.
class ProductOptionField extends StatefulWidget {
  const ProductOptionField({
    super.key,
    required this.api,
    required this.type,
    required this.all,
    required this.onChanged,
  });
  final Api api;
  final String type;

  /// Every kind and colour. A new one is added to it.
  final List<dynamic> all;

  /// Gets the letters, or null while what he typed is not one of them.
  final ValueChanged<String?> onChanged;

  @override
  State<ProductOptionField> createState() => _ProductOptionFieldState();
}

class _ProductOptionFieldState extends State<ProductOptionField> {
  final _text = TextEditingController();
  String? _chosen;

  Iterable<Json> get _options =>
      widget.all.cast<Json>().where((option) => option['type'] == widget.type);

  @override
  void initState() {
    super.initState();
    _text.addListener(_match);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Only the text he sees counts, so that a half-typed name never keeps the earlier choice.
  void _match() {
    final typed = _text.text.trim().toLowerCase();
    final letters =
        _options.where((o) => (o['name'] as String).toLowerCase() == typed).firstOrNull?['letters']
            as String?;
    if (letters == _chosen) return;
    _chosen = letters;
    widget.onChanged(letters);
  }

  Future<void> _add() async {
    final added = await askProductOption(
      context,
      api: widget.api,
      type: widget.type,
      all: widget.all,
      name: _chosen == null ? _text.text.trim() : '',
    );
    if (added == null || !mounted) return;
    setState(() => widget.all.add(added));
    _text.text = added['name'] as String;
  }

  @override
  Widget build(BuildContext context) {
    final isKind = widget.type == 'kind';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownMenu<String>(
          controller: _text,
          expandedInsets: EdgeInsets.zero,
          requestFocusOnTap: true,
          enableFilter: true,
          menuHeight: 320,
          label: Text(isKind ? tr('के हो?', 'What is it?') : tr('कुन रङ?', 'Which colour?')),
          hintText: tr('खोज्नुहोस्', 'Search'),
          dropdownMenuEntries: [
            for (final o in _options)
              DropdownMenuEntry(
                value: o['letters'] as String,
                label: o['name'] as String,
                trailingIcon: Text(o['letters'] as String),
                style: MenuItemButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  textStyle: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: Text(
              isKind
                  ? tr('नयाँ किसिम थप्ने', 'Add a new kind')
                  : tr('नयाँ रङ थप्ने', 'Add a new colour'),
            ),
          ),
        ),
      ],
    );
  }
}
