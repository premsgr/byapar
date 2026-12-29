import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'push.dart';
import 'screens/advance_requests_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/dues_screen.dart';
import 'screens/employee_home_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/my_advances_screen.dart';
import 'screens/my_salary_screen.dart';
import 'theme/app_theme.dart';
import 'utils/format.dart';
import 'utils/language.dart';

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
  bool? _signedIn;
  bool _pushStarted = false;
  String? _pushId;

  @override
  void initState() {
    super.initState();
    widget.api.onSignedOut = () {
      _navigator.currentState?.popUntil((route) => route.isFirst);
      setState(() => _signedIn = false);
    };
    isEnglish.addListener(_changeLanguage);
    loadLanguage().then((_) => widget.api.restore()).then(_enter);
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
      widget.api.setPushId(_pushId).ignore();
    }
  }

  void _openNews(Map<String, dynamic> data) {
    if (_signedIn != true) return;
    _navigator.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => widget.api.isEmployee
            ? data['open'] == 'salary'
                  ? MySalaryScreen(
                      api: widget.api,
                      month: Month.of(fromApiDate(data['from'] as String)),
                    )
                  : MyAdvancesScreen(api: widget.api)
            : switch (data['open']) {
                'attendance' => AttendanceScreen(api: widget.api),
                'receive' => DuesScreen(api: widget.api, receive: true),
                'pay' => DuesScreen(api: widget.api, receive: false),
                _ => AdvanceRequestsScreen(api: widget.api),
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
        null => const Scaffold(body: Center(child: CircularProgressIndicator())),
        false => LoginScreen(api: widget.api, onDone: () => _enter(true)),
        true when widget.api.isEmployee => EmployeeHomeScreen(api: widget.api),
        true => HomeScreen(api: widget.api),
      },
    );
  }
}
