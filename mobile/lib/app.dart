import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'push.dart';
import 'screens/advance_requests_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/business_picker_screen.dart';
import 'screens/dues_screen.dart';
import 'screens/employee_home_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/my_advances_screen.dart';
import 'screens/my_salary_screen.dart';
import 'theme/app_theme.dart';
import 'utils/format.dart';
import 'utils/language.dart';
import 'widgets/backdrop_scaffold.dart';
import 'widgets/dialogs.dart';

class ByaparApp extends StatefulWidget {
  const ByaparApp({super.key, required this.api, this.push});
  final Api api;
  final Push? push;

  @override
  State<ByaparApp> createState() => _ByaparAppState();
}

class _ByaparAppState extends State<ByaparApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late Api _api = widget.api;
  bool? _signedIn;
  bool _pushStarted = false;
  String? _pushId;

  @override
  void initState() {
    super.initState();
    _api.onSignedOut = () {
      _navigator.currentState?.popUntil((route) => route.isFirst);
      setState(() => _signedIn = false);
    };
    _api.onBusiness = _useBusiness;
    isEnglish.addListener(_changeLanguage);
    loadLanguage().then((_) => _api.restore()).then(_enter);
  }

  @override
  void dispose() {
    isEnglish.removeListener(_changeLanguage);
    super.dispose();
  }

  /// Every open screen builds its texts again. A plain setState would not reach those below the top one.
  void _changeLanguage() {
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    setState(() {});
    _sendPushId(); // Notifications come in the same language.
  }

  /// Closes every screen of the business he leaves, and starts with a new home screen.
  void _useBusiness(int? id) {
    _navigator.currentState?.popUntil((route) => route.isFirst);
    setState(() => _api = _api.forBusiness(id));
  }

  void _enter(bool signedIn) {
    setState(() => _signedIn = signedIn);
    if (!signedIn) return;
    _sendPushId();
    if (_pushStarted) return;
    _pushStarted = true;
    widget.push?.start(
      onId: (id) {
        _pushId = id;
        _sendPushId();
      },
      onMessage: (text, data) => _messenger.currentState?.showSnackBar(
        SnackBar(
          content: Text(text),
          persist: false,
          action: SnackBarAction(label: tr('हेर्ने', 'View'), onPressed: () => _openNews(data)),
        ),
      ),
      onOpened: _openNews,
    );
  }

  /// If this fails, it is sent again when the app is next opened.
  void _sendPushId() {
    if (_signedIn == true && _pushId != null) {
      _api.setPushId(_pushId).ignore();
    }
  }

  Future<void> _openNews(Map<String, dynamic> data) async {
    final navigator = _navigator.currentState;
    if (_signedIn != true || navigator == null) return;
    final business = int.tryParse('${data['business']}');
    if (!_api.isEmployee && business != null && business != _api.businessId) {
      // Switching closes the open screens, and they may hold typed work.
      final question = tr(
        'यो अर्को व्यवसायको खबर हो। अहिलेको काम छोडेर त्यहाँ जाने?',
        'This is about another business. Leave what you are doing and go there?',
      );
      if (navigator.canPop() &&
          !await confirm(navigator.context, question, yes: tr('हो, जाने', 'Yes, go'))) {
        return;
      }
      if (!mounted || _signedIn != true) return;
      _useBusiness(business);
    }
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => _api.isEmployee
            ? data['open'] == 'salary'
                  ? MySalaryScreen(api: _api, month: Month.of(fromApiDate(data['from'] as String)))
                  : MyAdvancesScreen(api: _api)
            : switch (data['open']) {
                'attendance' => AttendanceScreen(api: _api),
                'receive' => DuesScreen(api: _api, receive: true),
                'pay' => DuesScreen(api: _api, receive: false),
                _ => AdvanceRequestsScreen(api: _api),
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: tr('ब्यापार', 'Byapar'),
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      theme: appTheme,
      home: switch (_signedIn) {
        null => const BackdropScaffold(body: Center(child: CircularProgressIndicator())),
        false => LoginScreen(api: _api, onDone: () => _enter(true)),
        true when _api.isEmployee => EmployeeHomeScreen(api: _api),
        true when _api.businessId == null => BusinessPickerScreen(key: ObjectKey(_api), api: _api),
        true => HomeScreen(key: ObjectKey(_api), api: _api),
      },
    );
  }
}
