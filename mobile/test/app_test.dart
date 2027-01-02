import 'dart:convert';

import 'package:byapar/api/api_client.dart';
import 'package:byapar/app.dart';
import 'package:byapar/utils/csv.dart';
import 'package:byapar/utils/format.dart';
import 'package:byapar/utils/language.dart';
import 'package:byapar/utils/letters.dart';
import 'package:byapar/push.dart';
import 'package:byapar/screens/attendance_screen.dart';
import 'package:byapar/screens/bill_form_screen.dart';
import 'package:byapar/screens/bills_screen.dart';
import 'package:byapar/screens/business_picker_screen.dart';
import 'package:byapar/screens/business_screen.dart';
import 'package:byapar/screens/change_pin_screen.dart';
import 'package:byapar/screens/employee_home_screen.dart';
import 'package:byapar/screens/dues_screen.dart';
import 'package:byapar/screens/employees_screen.dart';
import 'package:byapar/screens/entries_screen.dart';
import 'package:byapar/screens/entry_form_screen.dart';
import 'package:byapar/screens/home_screen.dart';
import 'package:byapar/screens/money_screen.dart';
import 'package:byapar/screens/material_move_screen.dart';
import 'package:byapar/screens/party_screen.dart';
import 'package:byapar/screens/product_gallery_screen.dart';
import 'package:byapar/screens/product_screen.dart';
import 'package:byapar/screens/project_form_screen.dart';
import 'package:byapar/screens/project_screen.dart';
import 'package:byapar/screens/projects_screen.dart';
import 'package:byapar/screens/stock_item_form_screen.dart';
import 'package:byapar/screens/stock_screen.dart';
import 'package:byapar/widgets/cached_photo.dart';
import 'package:byapar/widgets/call_button.dart';
import 'package:byapar/theme/app_theme.dart';
import 'package:byapar/widgets/product_photo.dart';
import 'package:byapar/widgets/support_card.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nepali_utils/nepali_utils.dart' show NepaliDateTime;

class _FakePush implements Push {
  late void Function(String) onId;
  late void Function(String, Map<String, dynamic>) onMessage;
  late void Function(Map<String, dynamic>) onOpened;
  var starts = 0;

  @override
  Future<void> start({
    required void Function(String) onId,
    required void Function(String, Map<String, dynamic>) onMessage,
    required void Function(Map<String, dynamic>) onOpened,
  }) async {
    starts++;
    this.onId = onId;
    this.onMessage = onMessage;
    this.onOpened = onOpened;
  }
}

void main() {
  test('Nepali months turn into the right English dates', () {
    final month = Month(2083, 1);
    expect(apiDate(month.firstDay), '2026-04-14');
    expect(month.previous.label, 'चैत २०८२');
    expect(apiDate(month.previous.lastDay), '2026-04-13');
    expect(apiDate(month.next.firstDay), apiDate(addDays(month.lastDay, 1)));
    expect(apiDate(fromApiDate('2026-12-27')), '2026-12-27');
    final year = FiscalYear.of(fromApiDate('2026-04-14')); // the first day of 2083
    expect(year.label, 'आ.व. २०८२/८३');
    expect(year.fileName, 'fiscal-year-2082-83');
    expect(year.range['from'], apiDate(Month(2082, 4).firstDay));
    expect(year.next.range['from'], apiDate(addDays(Month(2083, 3).lastDay, 1)));
  });

  test('amounts can be typed in Nepali or English digits', () {
    expect(parseNumber('१२,५००.५०'), 12500.5);
    expect(parseNumber(' 5000 '), 5000);
    expect(parseNumber('abc'), null);
    expect(parseNumber(''), null);
    expect(rupees(126200), 'रु १,२६,२००');
    expect(rupees(0.29), 'रु ०.२९');
    expect(englishDigits('१२३४५६७८९'), '123456789');
    expect(localDigits('2083/84-7'), '२०८३/८४-७');
    expect(nepaliDate(fromApiDate('2026-04-14')), '2083-01-01');
  });

  test('the accountant files have no formulas, and no amounts for cancelled rows', () {
    final bill = {
      'number': '2083/84-1',
      'bsDate': '2083-09-13',
      'date': '2026-12-28',
      'customerName': '=SUM(A1) "Hari", Butwal',
      'customerPan': '',
      'subtotal': 70000,
      'discount': 0.5,
      'vat': 0,
      'total': 69999.5,
      'voided': false,
    };
    final bills = csv(
      billRows([
        bill,
        {...bill, 'voided': true},
      ]),
    ).split('\r\n');
    const start = '"2083/84-1","2083.09.13","2026-12-28","\'=SUM(A1) ""Hari"", Butwal","",';
    expect(bills[1], '${start}70000,0.5,0,69999.5,');
    expect(bills[2], '$start,,,,"रद्द"');

    final purchase = {
      'date': '2026-04-14',
      'partyName': 'Shyam',
      'pan': '123123123',
      'billNumber': '0012-5',
      'note': '-5 ply',
      'projectName': null,
      'amount': 200.5,
      'settled': 0,
      'hasPhoto': true,
      'voided': false,
    };
    final purchases = csv(
      entryRows([
        purchase,
        {...purchase, 'voided': true},
      ], isSale: false),
    ).split('\r\n');
    expect(
      purchases[1],
      '"2083.01.01","2026-04-14","Shyam","123123123","=""0012-5""","\'-5 ply",,200.5,0,"छ",',
    );
    expect(
      purchases[2],
      '"2083.01.01","2026-04-14","Shyam","123123123","=""0012-5""","\'-5 ply",,,,"छ","रद्द"',
    );
    final sales = csv(entryRows([purchase], isSale: true)).split('\r\n');
    expect(
      sales[1],
      '"2083.01.01","2026-04-14","Shyam","123123123","=""0012-5""","\'-5 ply",,200.5,0,"छ",',
    );
    expect(sales[0].split(',').length, sales[1].split(',').length);
    for (final file in [bills, purchases]) {
      expect(
        {for (final line in file.take(3)) line.replaceAll('", B', '').split(',').length}.length,
        1,
      );
    }
  });

  test('a new day starts full; a missing entry on a saved day is absent', () {
    expect(
      startingHours([
        {'employeeId': 1, 'hours': null},
      ]),
      {1: 8.0},
    );
    expect(
      startingHours([
        {'employeeId': 1, 'hours': 12},
        {'employeeId': 2, 'hours': null},
      ]),
      {1: 12.0, 2: 0.0},
    );
  });

  testWidgets('marks one person absent and saves the day', (tester) async {
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      if (request.method == 'PUT') {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"saved":2}', 200);
      }
      if (request.url.path == '/projects') {
        return http.Response('[{"id":"p1","name":"Hotel","partyName":"Hari","done":false}]', 200);
      }
      return http.Response(
        '[{"employeeId":1,"name":"Ram","hours":${sent == null ? null : 0},"projectId":"p1","projectName":"Hotel"},'
        '{"employeeId":2,"name":"Sita","hours":${sent == null ? null : 8},"projectId":null,"projectName":null}]',
        200,
      );
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AttendanceScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('आएन').first);
    await tester.pump();
    expect(find.text('प्रोजेक्ट: Hotel'), findsNothing); // hidden for someone absent
    await tester.tap(find.text('कुन प्रोजेक्ट? छान्नुहोस्'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hotel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();

    expect(sent!['date'], apiDate(today));
    expect(sent!['entries'], [
      {'employeeId': 1, 'hours': 0, 'projectId': null},
      {'employeeId': 2, 'hours': 8, 'projectId': 'p1'},
    ]);
    expect(find.text('सेभ भएको छ'), findsOneWidget);
  });

  testWidgets('a day chosen in the calendar shows its attendance', (tester) async {
    addTearDown(() => isEnglish.value = false);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final asked = <String?>[];
    final client = MockClient((request) async {
      if (request.url.path == '/attendance') asked.add(request.url.queryParameters['date']);
      return http.Response('[]', 200);
    });
    for (final english in [false, true]) {
      isEnglish.value = english;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: appTheme,
          home: AttendanceScreen(api: Api(client: client)),
        ),
      );
      await tester.pumpAndSettle();
      final date = find.byIcon(Icons.calendar_month);
      final back = find.byIcon(Icons.chevron_left);

      await tester.tap(date);
      await tester.pumpAndSettle();
      if (today.totalDays > today.day) {
        // A day still to come cannot be chosen.
        final tomorrow = find.widgetWithText(TextButton, number(today.day + 1));
        expect(tester.widget<TextButton>(tomorrow).onPressed, null);
      }
      await tester.tap(back.last);
      await tester.pumpAndSettle();
      final chosen = addDays(Month.of(today).previous.firstDay, 9);
      final cell = find.widgetWithText(TextButton, number(10));
      await tester.ensureVisible(cell);
      await tester.tap(cell);
      await tester.pumpAndSettle();
      expect(asked.last, apiDate(chosen));
      expect(find.text(dayLabel(chosen)), findsOneWidget);
    }
  });

  testWidgets('home adds up what is owed in each direction', (tester) async {
    final client = MockClient(
      (request) async => http.Response(
        request.url.path == '/parties'
            ? '[{"balance":5000},{"balance":-1200.5},{"balance":300},{"balance":0}]'
            : '[]',
        200,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('रु ५,३००'), findsOneWidget);
    expect(find.text('रु १,२००.५'), findsOneWidget);
  });

  testWidgets('the list reloads after a failure and after a new entry', (tester) async {
    var requests = 0;
    final client = MockClient((request) async {
      if (requests++ == 0) throw http.ClientException('no signal');
      return http.Response('[{"id":1,"name":"Shyam","balance":$requests}]', 200);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: MoneyScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('फेरि प्रयास'));
    await tester.pumpAndSettle();
    expect(find.text('पाउनु छ रु २'), findsNWidgets(2));

    await tester.tap(find.text('बेचेको'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('पाउनु छ रु ३'), findsNWidgets(2));
  });

  testWidgets('a sale is confirmed first, and a retry sends the same id', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      sent.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (sent.length == 1) throw http.ClientException('no signal');
      return http.Response('{"id":"x"}', 201);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EntryFormScreen(
          api: Api(client: client),
          kind: 'sale',
          party: const {'id': 7, 'name': 'Shyam'},
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), '५००००');
    await tester.enterText(find.byType(TextField).at(1), '60000');
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(find.textContaining('जम्मा रकमभन्दा बढी'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), '20000');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('सेभ गर्नुहोस्'));
      await tester.pumpAndSettle();
      expect(find.textContaining('बाँकी रु ३०,०००'), findsOneWidget);
      expect(sent.length, i);
      await tester.tap(find.text('हो, ठीक छ'));
      await tester.pumpAndSettle();
    }
    expect(sent[0], sent[1]);
    expect(sent[0]['partyId'], 7);
    expect(sent[0]['kind'], 'sale');
    expect(sent[0]['amount'], 50000);
    expect(sent[0]['settled'], 20000);
  });

  testWidgets('a purchase offers to add the supplier PAN, and sends the bill number', (
    tester,
  ) async {
    final sent = <String, dynamic>{};
    final client = MockClient((request) async {
      if (request.method == 'GET') return http.Response('{"entries":[]}', 200);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      sent[request.url.path] = body;
      return http.Response(
        '{"id":7,"name":"Shyam","pan":"${body['pan']}","openingBalance":0}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EntryFormScreen(
          api: Api(client: client),
          kind: 'purchase',
          party: const {'id': 7, 'name': 'Shyam', 'phone': '', 'pan': '', 'openingBalance': 0},
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'जम्मा रकम'), '500');
    await tester.enterText(
      find.widgetWithText(TextField, 'साहुको बिल नं. (नलेखे पनि हुन्छ)'),
      '००१२-५',
    );
    await tester.ensureVisible(find.text('साहुको PAN नम्बर राख्ने'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('साहुको PAN नम्बर राख्ने'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'PAN नम्बर (नलेखे पनि हुन्छ)'),
      '१२३१२३१२३',
    );
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect((sent['/parties/7'] as Map)['pan'], '123123123');
    expect(find.text('PAN 123123123'), findsOneWidget);
    expect(find.text('500'), findsOneWidget); // what he typed is still there

    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हो, ठीक छ'));
    await tester.pumpAndSettle();
    expect((sent['/entries'] as Map)['billNumber'], '0012-5');
  });

  test('the same supplier bill is found however the number was typed', () {
    Map<String, dynamic> entry(
      String billNumber, {
      String kind = 'purchase',
      bool voided = false,
    }) => {'id': 'e1', 'kind': kind, 'billNumber': billNumber, 'voided': voided};
    expect(sameBill([entry('0012-A')], '१२-a ', id: 'new'), isNotNull);
    expect(sameBill([entry('125')], '12-5', id: 'new'), null);
    expect(sameBill([entry('')], '0', id: 'new'), null);
    expect(sameBill([entry('12', voided: true)], '12', id: 'new'), null);
    expect(sameBill([entry('12', kind: 'sale')], '12', id: 'new'), null);
    expect(sameBill([entry('12')], '12', id: 'e1'), null); // a retry of the same entry
  });

  testWidgets('a bill entered twice is saved only after a warning', (tester) async {
    var saved = 0;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        saved++;
        return http.Response('{"id":"x"}', 201);
      }
      return http.Response(
        '{"entries":[{"id":"e1","kind":"purchase","billNumber":"0012","voided":false,'
        '"amount":900,"date":"2026-12-20"}]}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EntryFormScreen(
          api: Api(client: client),
          kind: 'purchase',
          party: const {'id': 7, 'name': 'Shyam', 'pan': '123123123'},
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, 'जम्मा रकम'), '900');
    await tester.enterText(
      find.widgetWithText(TextField, 'साहुको बिल नं. (नलेखे पनि हुन्छ)'),
      '12',
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('सेभ गर्नुहोस्');
    expect(find.textContaining('यो बिल पहिल्यै लेखिएको छ!'), findsOneWidget);
    await tap('होइन');
    expect(find.byType(AlertDialog), findsNothing);
    await tap('सेभ गर्नुहोस्');
    await tap('अर्कै बिल हो');
    expect(saved, 0);
    await tap('हो, ठीक छ');
    expect(saved, 1);
  });

  testWidgets('an older purchase gets its bill number, with the same warning', (tester) async {
    String? path, body;
    String entry(String id, String billNumber) =>
        '{"id":"$id","kind":"purchase","billNumber":"$billNumber","voided":false,"amount":900,'
        '"settled":0,"date":"2026-12-20","note":"","hasPhoto":true,"projectName":null}';
    final client = MockClient((request) async {
      if (request.method == 'PATCH') {
        path = request.url.path;
        body = request.body;
        return http.Response('{"id":"e1"}', 200);
      }
      return http.Response(
        '{"id":7,"name":"Shyam","phone":"","pan":"","openingBalance":0,"balance":0,'
        '"entries":[${entry('e1', '')},${entry('e2', '12')}]}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: PartyScreen(
          api: Api(client: client),
          partyId: 7,
          name: 'Shyam',
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('बिल नं. थप्ने');
    await tester.enterText(find.byType(TextField), '०१२');
    await tap('ठीक छ');
    expect(find.textContaining('यो बिल पहिल्यै लेखिएको छ!'), findsOneWidget);
    await tap('होइन');
    expect(body, null);

    await tap('बिल नं. थप्ने');
    await tester.enterText(find.byType(TextField), '१३');
    await tap('ठीक छ');
    expect([path, body], ['/entries/e1', '{"billNumber":"13"}']);
  });

  testWidgets('going back with typed work asks first', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => EntryFormScreen(api: Api(), kind: 'received'),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '500');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('होइन'));
    await tester.pumpAndSettle();
    expect(find.text('500'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('हो, जाने'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a project adds up its items and sends them', (tester) async {
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      if (request.url.path == '/products') {
        return http.Response(
          '[{"id":4,"name":"Royal table","code":"TAW1","price":9000,"photo":null,"parts":0,"joined":0,"painted":0}]',
          200,
        );
      }
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ProjectFormScreen(
          api: Api(client: client),
          project: const {
            'id': 'p1',
            'name': 'Hotel',
            'note': '',
            'partyId': 7,
            'partyName': 'Hari',
            'items': [
              {
                'name': 'Chair',
                'quantity': 12,
                'price': 4500,
                'amount': 54000,
                'productId': 2,
                'code': 'CHB3',
                'photo': null,
              },
            ],
          },
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.text('जम्मा दाम रु ५४,०००'), findsOneWidget);
    await tap('अर्को सामान थप्ने');
    Future<void> type(String label, String value) =>
        tester.enterText(find.widgetWithText(TextField, label).last, value);
    await type('साइज (नलेखे पनि हुन्छ)', '6 x 4 ft');
    await type('विशेष कुरा (नलेखे पनि हुन्छ)', 'Round corners');
    await tap('सेभ गर्नुहोस्');
    expect(find.text('सामान छान्नुहोस्'), findsNWidgets(3)); // both fields and the message
    await type('एउटाको दाम', '8000');
    // Picking a product keeps the price he typed.
    await tester.tap(find.text('सामान छान्नुहोस्').at(1));
    await tester.pumpAndSettle();
    await type('नाम वा कोड खोज्नुहोस्', 'ROYAL table');
    await tester.pump();
    expect(find.textContaining('नयाँ थप्ने'), findsOneWidget); // another design can share the name
    await type('नाम वा कोड खोज्नुहोस्', 'Royal');
    await tester.pump();
    await tap('“Royal” नयाँ थप्ने');
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Royal'), findsOneWidget); // the new product's name
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Royal table');
    await tap('सेभ गर्नुहोस्');
    expect(find.text('Royal table: कति वटा लेख्नुहोस्'), findsOneWidget);
    expect(sent, null);
    await type('कति वटा', '२');
    await tester.pump();
    expect(find.text('जम्मा दाम रु ७०,०००'), findsOneWidget);
    expect(find.text('कोड TAW1'), findsOneWidget);
    expect(find.text('कोड CHB3'), findsOneWidget);
    await tap('अर्को सामान थप्ने'); // left empty, so not sent
    await tap('सेभ गर्नुहोस्');
    expect(sent!['partyId'], 7);
    expect(sent!['items'], [
      {'name': 'Chair', 'quantity': 12, 'price': 4500, 'size': '', 'note': '', 'productId': 2},
      {
        'name': 'Royal table',
        'quantity': 2,
        'price': 8000,
        'size': '6 x 4 ft',
        'note': 'Round corners',
        'productId': 4,
      },
    ]);
  });

  testWidgets('a loss is called a loss, and the sale starts with what is not yet billed', (
    tester,
  ) async {
    final client = MockClient(
      (request) async => http.Response(
        '{"id":"p1","name":"Hotel","note":"","done":false,"partyId":7,"partyName":"Hari",'
        '"price":70000,"sold":20000,"labour":60000,"material":15000,"other":500,"cost":75500,'
        '"profit":-5500,"items":[],"workers":[],"purchases":[],"costs":[],"materials":[],"bills":[],"discount":0,'
        '"received":0,"due":70000,"payments":[]}',
        200,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ProjectScreen(
          api: Api(client: client),
          projectId: 'p1',
          name: 'Hotel',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('घाटा रु ५,५००'), findsOneWidget);
    await tester.tap(find.text('ग्राहकको हिसाबमा चढाउने'));
    await tester.pumpAndSettle();
    expect(find.text('Hari'), findsOneWidget);
    expect(find.text('५०,०००'), findsOneWidget);
    await tester.pageBack(); // nothing typed, so it does not ask
    await tester.pumpAndSettle();
    expect(find.text('घाटा रु ५,५००'), findsOneWidget);
  });

  testWidgets('a project shows what is left to pay, and takes a payment from its customer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final sent = <String, dynamic>{};
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent[request.url.path] = request.body;
        return http.Response('{"id":"x"}', 201);
      }
      return http.Response(
        '{"id":"p1","name":"Hotel","note":"","done":true,"partyId":7,"partyName":"Hari",'
        '"price":70000,"sold":70000,"labour":0,"material":0,"other":0,"cost":0,'
        '"profit":65000,"items":[],"workers":[],"purchases":[],"costs":[],"materials":[],"bills":[],'
        '"discount":5000,"received":20000,"due":45000,"payments":['
        '{"id":"e2","kind":"discount","amount":5000,"date":"2026-12-21","note":"","voided":false},'
        '{"id":"e1","kind":"received","amount":20000,"date":"2026-12-20","note":"","voided":false}]}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ProjectScreen(
          api: Api(client: client),
          projectId: 'p1',
          name: 'Hotel',
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    expect(find.text('पाउन बाँकी'), findsOneWidget);
    expect(find.text('रु ४५,०००'), findsOneWidget);
    expect(find.text('छुट रु ५,०००'), findsOneWidget);
    await tap('छुट दिने');
    expect(find.text('बिलको फोटो थप्ने'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap('पैसा पाएको');
    await tester.enterText(find.byType(TextField).first, '१५०००');
    await tap('सेभ गर्नुहोस्');
    await tap('हो, ठीक छ');
    final body = jsonDecode(sent['/entries'] as String) as Map<String, dynamic>;
    expect(
      [body['kind'], body['partyId'], body['projectId'], body['amount']],
      ['received', 7, 'p1', 15000],
    );

    // Cancelling is red, both where it starts and where it is confirmed.
    Color? colourOf(String label) =>
        tester.renderObject<RenderParagraph>(find.text(label).last).text.style?.color;
    expect(colourOf('रद्द गर्ने'), appTheme.colorScheme.error);
    await tester.tap(find.text('रद्द गर्ने').last);
    await tester.pumpAndSettle();
    final yes = find.ancestor(of: find.text('हो, रद्द'), matching: find.byType(FilledButton));
    expect(
      tester.widget<FilledButton>(yes).style?.backgroundColor?.resolve({}),
      appTheme.colorScheme.error,
    );
    await tap('हो, रद्द');
    expect(sent.containsKey('/entries/e1/void'), isTrue);
  });

  testWidgets('money received offers only the projects of its customer', (tester) async {
    final client = MockClient(
      (request) async => http.Response(
        '[{"id":"p1","name":"Hotel","partyId":7,"partyName":"Hari","done":true},'
        '{"id":"p2","name":"School","partyId":8,"partyName":"Sita","done":false}]',
        200,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EntryFormScreen(
          api: Api(client: client),
          kind: 'received',
          party: const {'id': 7, 'name': 'Hari'},
        ),
      ),
    );
    await tester.tap(find.text('कुन प्रोजेक्टको लागि? (नछाने पनि हुन्छ)'));
    await tester.pumpAndSettle();
    expect(find.text('School'), findsNothing);
    await tester.tap(find.text('Hotel'));
    await tester.pumpAndSettle();
    expect(find.text('प्रोजेक्ट: Hotel'), findsOneWidget);
  });

  testWidgets('furniture moves on a stage, and a count records the difference', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{"id":"x"}', 201);
      }
      return http.Response(
        '{"id":1,"name":"Chair","code":"CHW1","price":0,"parts":10,"joined":4,"painted":0,"projects":[],"moves":[]}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ProductScreen(
          api: Api(client: client),
          productId: 1,
          name: 'Chair',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('अर्को चरणमा').at(1)); // joined
    await tester.pumpAndSettle();
    expect(find.text('पार्ट्स तयार'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '५');
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty); // only 4 are there
    await tester.enterText(find.byType(TextField).first, '३');
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect([sent[0]['from'], sent[0]['to'], sent[0]['quantity']], ['joined', 'painted', 3]);

    await tester.tap(find.text('गन्ती मिलाउने').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '8');
    await tester.tap(find.text('ठीक छ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हो, ठीक छ'));
    await tester.pumpAndSettle();
    expect([sent[1]['from'], sent[1]['to'], sent[1]['quantity']], ['parts', null, 2]);
  });

  testWidgets('the photo of a product stays in the top half while its details scroll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    const product = {
      'id': 9,
      'name': 'Royal Sofa with carved arms',
      'code': 'SO3W24',
      'size': '7x4',
      'price': 1234567,
      'photo': 'half',
      'parts': 10,
      'joined': 4,
      'painted': 2,
      'delivered': 1,
      'projects': <Json>[
        {
          'projectName': 'Hotel',
          'partyName': 'Hari',
          'quantity': 3,
          'size': '',
          'price': 500,
          'note': '',
        },
      ],
      'moves': <Json>[],
    };
    final api = Api(
      client: MockClient(
        (request) async => request.url.path.endsWith('/photo')
            ? http.Response.bytes(png, 200)
            : http.Response(jsonEncode(product), 200),
      ),
    );
    for (final screen in [
      ProductScreen(api: api, productId: 9, name: 'Sofa'),
      ProductGalleryScreen(api: api, products: const [product], index: 0),
    ]) {
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: appTheme, home: screen));
      await tester.pumpAndSettle();
      final before = tester.getRect(find.byType(CachedPhoto));
      expect(before.height, inInclusiveRange(150, 320), reason: '$screen');
      await tester.scrollUntilVisible(
        find.textContaining('Hari, Hotel'),
        100,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)),
      );
      expect(tester.getRect(find.byType(CachedPhoto)), before);
      expect(tester.takeException(), null, reason: '$screen');
    }
  });

  testWidgets('furniture is searched, and its photos swiped with the stock on them', (
    tester,
  ) async {
    String product(int id, String name, String code, int painted, int delivered) =>
        '{"id":$id,"name":"$name","code":"$code","size":"","price":0,"photo":null,"colour":"Gold",'
        '"projects":[{"projectName":"Hotel","partyName":"Hari","quantity":3,"size":"2x2","price":500,"note":"2078-03-01"}],'
        '"parts":0,"joined":0,"painted":$painted,"delivered":$delivered,"moves":[]}';
    final client = MockClient(
      (request) async => http.Response(switch (request.url.path) {
        '/products/3' => product(3, 'Sofa', 'SOB1', 1, 8),
        _ =>
          '[${product(1, 'Sofa', 'SOW1', 2, 0)},${product(2, 'Chair', 'CHW1', 5, 0)},'
              '${product(3, 'Sofa', 'SOB1', 0, 7)}]',
      }, 200),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: StockScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'so');
    await tester.pumpAndSettle();
    expect(find.text('Chair'), findsNothing);

    await tester.tap(find.textContaining('SOW1'));
    await tester.pumpAndSettle();
    expect(find.text('१ / २'), findsOneWidget);
    expect(find.textContaining('रङ लगाएको, तयार २'), findsOneWidget);
    expect(find.textContaining('रङ Gold'), findsOneWidget);
    expect(find.textContaining('प्रोजेक्टमा ३ वटा'), findsOneWidget);
    expect(find.text('Hari, Hotel\n३ वटा, साइज 2x2, एउटाको रु ५००\n2078-03-01'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('२ / २'), findsOneWidget);
    expect(find.textContaining('SOB1, रङ Gold\nअहिले छैन\nग्राहकलाई पठाएको ७'), findsOneWidget);

    await tester.tap(find.text('स्टक र पहिलेको लेखाइ'));
    await tester.pumpAndSettle();
    expect(find.byType(ProductScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('२ / २'), findsOneWidget);
    expect(find.textContaining('ग्राहकलाई पठाएको ८'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('भेटिएन'), findsOneWidget);
  });

  testWidgets('material used on a project needs a price', (tester) async {
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"id":"x"}', 201);
      }
      return http.Response('[{"id":"p1","name":"Hotel","partyName":"Hari","done":false}]', 200);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: MaterialMoveScreen(
          api: Api(client: client),
          material: const {'id': 1, 'name': 'Ply', 'unit': 'kg', 'quantity': 5.5, 'price': null},
          isUse: true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '2.5');
    await tester.tap(find.textContaining('कुन प्रोजेक्टमा?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hotel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(sent, null);
    await tester.enterText(find.byType(TextField).at(1), '100');
    await tester.pump();
    expect(find.textContaining('रु २५० खर्च'), findsOneWidget);
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(
      [sent!['kind'], sent!['quantity'], sent!['price'], sent!['projectId']],
      ['used', 2.5, 100, 'p1'],
    );
  });

  testWidgets('a bill shows VAT only when registered, and sends the discount', (tester) async {
    Map<String, dynamic>? sent;
    var registered = false;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"id":"x"}', 201);
      }
      return http.Response(
        '{"name":"Byapar","address":"Butwal","phone":"","pan":"123456789",'
        '"vatRegistered":$registered,"vatRate":13}',
        200,
      );
    });
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: appTheme,
          home: BillFormScreen(
            api: Api(client: client),
            project: const {
              'id': 'p1',
              'partyName': 'Hari',
              'price': 1000,
              'items': <dynamic>[],
              'customer': {'address': 'Palpa', 'pan': ''},
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '१००');
      await tester.pump();
    }

    await show();
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '1');
    await tester.pump();
    final field = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(field.focusNode.hasFocus, true); // the first digit must not close the keyboard
    await tester.enterText(find.byType(TextField).first, '१००');
    await tester.pump();
    expect(find.textContaining('भ्याट'), findsNothing);
    expect(find.text('रु ९००'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '१२३');
    await tester.tap(find.widgetWithText(FilledButton, 'बिल बनाउने'));
    await tester.pumpAndSettle();
    expect(find.text('PAN नम्बर ९ अंकको हुन्छ'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '९८७६५४३२१');
    await tester.tap(find.widgetWithText(FilledButton, 'बिल बनाउने'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हो, बनाउने'));
    await tester.pumpAndSettle();
    expect(sent!['discount'], 100);
    expect(sent!['customerAddress'], 'Palpa');
    expect(sent!['customerPan'], '987654321');
    expect(sent!['bsDate'], nepaliDate(today));

    registered = true;
    await show();
    expect(find.text('रु ११७'), findsOneWidget);
    expect(find.text('रु १,०१७'), findsOneWidget);
  });

  testWidgets('a bill without a project takes products, warns about stock, and opens', (
    tester,
  ) async {
    final sent = <String, Map<String, dynamic>>{};
    const chair =
        '{"id":1,"name":"Dining chair","code":"CHW1","size":"2x2","price":3000,"parts":0,"joined":0,"painted":1}';
    const sofa =
        '{"id":2,"name":"Garden sofa","code":"SO3W1","price":25000,"parts":0,"joined":0,"painted":0}';
    const newSofa =
        '{"id":3,"name":"Royal sofa","code":"SO3W2","price":26000,"parts":0,"joined":0,"painted":0}';
    const bill =
        '{"id":"b1","number":"2083/84-7","date":"2026-12-28","customerName":"Hari","subtotal":38500,'
        '"discount":0,"vatRate":0,"vat":0,"total":38500,"voided":false,'
        '"items":[{"name":"Dining chair","code":"CHW1","size":"2x2","quantity":4,"price":3000,"amount":12000}]}';
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.url.path == '/product-options') {
        return http.Response(
          '[{"id":1,"type":"kind","name":"Sofa","letters":"SO"},{"id":2,"type":"kind","name":"Door","letters":"DO"},'
          '{"id":3,"type":"colour","name":"Black","letters":"B"},{"id":4,"type":"colour","name":"Wood","letters":"W"}]',
          200,
        );
      }
      if (request.method == 'POST') {
        sent[path] = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(path == '/products' ? newSofa : '{"id":"b1"}', 201);
      }
      return http.Response(switch (path) {
        '/business' =>
          '{"name":"Byapar","address":"Butwal","phone":"","pan":"123456789",'
              '"vatRegistered":false,"vatRate":13}',
        '/parties' => '[{"id":7,"name":"Hari"}]',
        '/parties/7' => '{"id":7,"name":"Hari","customer":{"address":"Palpa","pan":""}}',
        '/products' => '[$chair,$sofa]',
        '/bills' => '{"count":0,"total":0,"vat":0,"bills":[]}',
        _ => bill,
      }, 200);
    });
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: BillsScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> type(String label, String value) async {
      await tester.enterText(find.widgetWithText(TextField, label).last, value);
      await tester.pumpAndSettle();
    }

    await tap('नयाँ बिल');
    await tap('ग्राहक छान्नुहोस्');
    await tap('Hari');
    expect(find.text('Palpa'), findsOneWidget);

    // An existing product, found by its code, fills in its price.
    await tap('मेरा सामानबाट थप्ने');
    await type('नाम वा कोड खोज्नुहोस्', 'chw');
    expect(find.text('Garden sofa'), findsNothing);
    await tap('Dining chair');
    expect(find.text('रु ३,०००'), findsWidgets);
    await type('कति वटा', '४');

    // A new one: the same kind is offered first, then the server gives the code.
    await tap('मेरा सामानबाट थप्ने');
    await tap('नयाँ सामान');
    await tap('सेभ गर्नुहोस्');
    expect(sent, isEmpty);
    await type('के हो?', 'sofa');
    await type('कोडमा साइज वा सिट', '३');
    expect(find.text('Garden sofa'), findsNothing);
    await type('कुन रङ?', 'Wood');
    expect(find.text('Garden sofa'), findsOneWidget);
    await type('नाम', 'Royal sofa');
    await type('डिजाइन नं.', '०');
    await tap('सेभ गर्नुहोस्');
    expect(find.text('डिजाइन नं. मिलेन'), findsOneWidget);
    await type('डिजाइन नं.', '५३');
    expect(find.text('कोड: SO3W53'), findsOneWidget);
    await type('साइज (नलेखे पनि हुन्छ)', '7x4');
    await type('एउटाको दाम (नलेखे पनि हुन्छ)', '२६०००');
    await tap('सेभ गर्नुहोस्');
    expect(sent, isEmpty); // it asks about the missing photo first
    await tap('हो, सेभ गर्ने');
    expect(sent['/products']!.remove('requestId'), isNotNull);
    expect(sent['/products'], {
      'name': 'Royal sofa',
      'size': '7x4',
      'price': 26000,
      'codePrefix': 'SO3W',
      'designNo': 53,
    });

    await tap('आफै लेखेर थप्ने');
    await tap('बिल बनाउने');
    expect(find.text('सामान वा कामको नाम लेख्नुहोस्'), findsOneWidget);
    await type('सामान वा काम (मर्मत, भाडा)', 'Repair');
    await type('कति वटा', '२');
    await type('एउटाको दाम', '२५०');
    await type('अहिले तिरेको (नतिरे खाली छोड्नुहोस्)', '८५००');
    await tap('बिल बनाउने');
    expect(find.textContaining('Dining chair (CHW1): स्टकमा तयार १ वटा मात्र छ'), findsOneWidget);
    expect(find.textContaining('बाँकी रु ३०,०००'), findsOneWidget);
    await tap('हो, बनाउने');
    final body = sent['/bills']!;
    expect([body['partyId'], body['settled'], body['customerAddress']], [7, 8500, 'Palpa']);
    expect(body['items'], [
      {'productId': 1, 'quantity': 4, 'price': 3000},
      {'productId': 3, 'quantity': 1, 'price': 26000},
      {'name': 'Repair', 'quantity': 2, 'price': 250},
    ]);
    expect(find.textContaining('२०८३/८४-७'), findsOneWidget);
    expect(find.text('हेर्ने / छाप्ने'), findsOneWidget);
    expect(find.textContaining('CHW1, साइज 2x2'), findsOneWidget);
    expect(body.containsKey('project'), false);

    // For work that has not started: a project with the advance.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('नयाँ बिल');
    await tap('ग्राहक छान्नुहोस्');
    await tap('Hari');
    await tap('अब बनाउने');
    await tap('मेरा सामानबाट थप्ने');
    await tap('Dining chair');
    await type('कति वटा', '४');
    await type('पेस्की पाएको (नपाए खाली छोड्नुहोस्)', '५०००');
    await tap('बिल बनाउने');
    expect(find.text('प्रोजेक्टको नाम लेख्नुहोस्'), findsOneWidget);
    await type('प्रोजेक्टको नाम', 'Hotel');
    await tap('बिल बनाउने');
    expect(find.textContaining('स्टकमा तयार १ वटा मात्र'), findsNothing); // still to be made
    expect(find.textContaining('नयाँ प्रोजेक्ट “Hotel” सुरु हुन्छ'), findsOneWidget);
    await tap('हो, बनाउने');
    expect((sent['/bills']!['project'] as Map)['name'], 'Hotel');
    expect(sent['/bills']!['settled'], 5000);
  });

  testWidgets('a product keeps its code, or gets another', (tester) async {
    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      if (request.url.path == '/product-options') {
        return http.Response(
          '[{"id":1,"type":"kind","name":"Sofa","letters":"SO"},{"id":2,"type":"kind","name":"Door","letters":"DO"},'
          '{"id":3,"type":"colour","name":"Black","letters":"B"},{"id":4,"type":"colour","name":"Wood","letters":"W"}]',
          200,
        );
      }
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response('{"id":1}', 200);
    });
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: appTheme,
          home: StockItemFormScreen(
            api: Api(client: client),
            isMaterial: false,
            item: {'id': 1, 'name': 'Door', 'code': 'CHW1', 'price': 0},
          ),
        ),
      );
    }

    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    Future<void> save() async {
      await tester.tap(find.text('सेभ गर्नुहोस्'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('हो, सेभ गर्ने'));
      await tester.pumpAndSettle();
    }

    await show();
    await save();
    expect(sent, {'name': 'Door', 'size': '', 'price': 0});

    await show();
    expect(find.text('के हो?'), findsNothing);
    await tester.tap(find.text('कोड फेर्ने'));
    await tester.pumpAndSettle();
    // Searching shows only what matches, and choosing it gives its letters.
    await tester.enterText(find.widgetWithText(TextField, 'के हो?'), 'do');
    await tester.pumpAndSettle();
    expect(find.text('Sofa').hitTestable(), findsNothing);
    await tester.tap(find.widgetWithText(MenuItemButton, 'Door').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'कुन रङ?'), 'Blac');
    await tester.pumpAndSettle();
    expect(find.textContaining('कोड: DOB'), findsNothing); // half typed is not chosen
    await tester.enterText(find.widgetWithText(TextField, 'कुन रङ?'), 'Black');
    await tester.pumpAndSettle();
    expect(find.textContaining('कोड: DOB'), findsOneWidget);
    await save();
    expect(sent!['codePrefix'], 'DOB');
  });

  testWidgets('product photos load once, and again when replaced or failed', (tester) async {
    final asked = <String>[];
    var fail = true;
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    final api = Api(
      client: MockClient((request) async {
        asked.add(request.url.path);
        return fail ? http.Response('{"error":"x"}', 500) : http.Response.bytes(png, 200);
      }),
    );
    Future<void> show(String? photo) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProductPhoto(
            key: UniqueKey(),
            api: api,
            product: {'id': 5, 'name': 'Sofa', 'photo': photo},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(null);
    expect(find.text('फोटो छैन'), findsOneWidget);
    expect(asked, isEmpty);
    await show('a');
    expect(find.byIcon(Icons.broken_image), findsOneWidget);
    fail = false;
    await show('a');
    expect(find.bySemanticsLabel('Sofa को फोटो'), findsOneWidget);
    await show('a');
    expect(asked, ['/products/5/photo', '/products/5/photo']);
    await show('b');
    expect(asked.length, 3);
  });

  testWidgets('bills are listed by month, with the total from the server', (tester) async {
    final asked = <Map<String, String>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/bills') asked.add(request.url.queryParameters);
      return http.Response(
        request.url.path == '/bills'
            ? '{"count":1,"total":5000,"vat":575.22,"bills":[{"id":"b2","number":"2083/84-2","bsDate":"2083-09-13","customerName":"Hari","total":5000,'
                  '"voided":false,"projectId":"p1","projectName":"Hotel"},'
                  '{"id":"b1","number":"2083/84-1","bsDate":"2083-09-12","customerName":"Sita","total":900,'
                  '"voided":true,"projectId":"p2","projectName":"Home"}]}'
            : '[]',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ProjectsScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('सबै बिल'));
    await tester.pumpAndSettle();
    expect(find.text('जम्मा १ बिल'), findsOneWidget);
    expect(find.text('रु ५,०००'), findsOneWidget);
    expect(find.text('रु ५७५.२२'), findsOneWidget);
    expect(find.textContaining('२०८३/८४-१'), findsOneWidget);
    expect(find.textContaining('रद्द भयो'), findsOneWidget);

    await tester.tap(find.byTooltip('अघिल्लो'));
    await tester.pumpAndSettle();
    final month = Month.of(today);
    expect(asked, [month.range, month.previous.range]);
    expect(find.text(month.previous.label), findsOneWidget);

    await tester.tap(find.text('आर्थिक वर्ष'));
    await tester.pumpAndSettle();
    final year = FiscalYear.of(today);
    expect(asked.last, year.range);
    expect(find.text(year.label), findsOneWidget);
  });

  testWidgets('sales and purchases each open their own list', (tester) async {
    final asked = <String?>[];
    final client = MockClient((request) async {
      if (request.url.path == '/parties') return http.Response('[]', 200);
      asked.add(request.url.queryParameters['kind']);
      return http.Response(
        '{"count":1,"total":7000,"entries":[{"id":"e1","date":"2026-12-20","partyId":1,'
        '"partyName":"Hari","note":"","projectName":null,"amount":7000,"settled":0,'
        '"hasPhoto":false,"voided":false,"billNumber":null}]}',
        200,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: MoneyScreen(api: Api(client: client)),
      ),
    );
    for (final (button, total) in [
      ('सबै बेचेको', 'जम्मा १ पटक बेचेको'),
      ('सबै किनेको', 'जम्मा १ पटक किनेको'),
    ]) {
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.text(total), findsOneWidget);
      await tester.pageBack();
    }
    expect(asked, ['sale', 'purchase']);
  });

  testWidgets('an employee gets their own home, only to read, and is sent out when it ends', (
    tester,
  ) async {
    var signedOut = false;
    final asked = <String>[];
    final client = MockClient((request) async {
      if (signedOut) return http.Response('{"error":"signed_out"}', 401);
      asked.add(request.url.path);
      return http.Response(switch (request.url.path) {
        '/me/month' =>
          '{"salary":{"due":2000,"carried":500,"overtime":0,"hours":8,"earned":1800,"advance":300,'
              '"paid":0},"days":[{"date":"2026-12-20","hours":8}],'
              '"payments":[{"id":"x","kind":"advance","amount":300,"paidOn":"2026-12-20","note":"","voided":false}]}',
        '/me/projects' =>
          '[{"id":"p1","name":"Hotel","note":"Palpa","done":false,"partyName":"Hari"}]',
        '/me/projects/p1' =>
          '{"id":"p1","name":"Hotel","note":"Palpa","done":false,"partyName":"Hari",'
              '"items":[{"name":"Table","quantity":2,"productId":4,"code":"TAB1","photo":null}]}',
        _ => '{"token":"t","role":"employee"}',
      }, 200);
    });
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(ByaparApp(api: Api(client: client)));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('भित्र जानुहोस्');
    expect(find.text('स्टक'), findsNothing);
    await tap('मेरो तलब');
    expect(find.text('पाउन बाँकी रु २,०००'), findsOneWidget);
    expect(find.text('पेस्की रु ३००'), findsOneWidget);
    expect(find.text('− रु ३००'), findsOneWidget);
    expect(find.text('तलब दिने'), findsNothing);
    expect(find.text('रद्द'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('प्रोजेक्ट');
    await tap('Hotel');
    expect(find.text('Palpa'), findsOneWidget);
    expect(find.textContaining('कोड TAB1'), findsOneWidget);
    expect(find.textContaining('रु '), findsNothing);
    expect(asked, ['/login', '/me/business', '/me/month', '/me/projects', '/me/projects/p1']);

    // Opened again, it is still an employee's.
    await tester.pumpWidget(
      ByaparApp(
        key: UniqueKey(),
        api: Api(client: client),
      ),
    );
    await tester.pumpAndSettle();
    signedOut = true;
    await tap('कामदार');
    expect(find.text('भित्र जानुहोस्'), findsOneWidget);
  });

  testWidgets('a phone that is signed in opens the home of the owner', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'token': 't', 'role': 'owner', 'business': '1'});
    final client = MockClient((_) async => http.Response('[]', 200));
    await tester.pumpWidget(ByaparApp(api: Api(client: client)));
    await tester.pumpAndSettle();
    expect(find.text('स्टक'), findsOneWidget);
    await tester.tap(find.byTooltip('मेनु'));
    await tester.pumpAndSettle();
    expect(find.text('पसलको विवरण'), findsOneWidget);
    await tester.tap(find.text('सेटिङ'));
    await tester.pumpAndSettle();
    expect(find.text('एपको भर्सन'), findsOneWidget);
    expect(find.text(SupportCard.version), findsOneWidget);
    await tester.tap(find.text('पिन फेर्ने'));
    await tester.pumpAndSettle();
    expect(find.textContaining('एप राखिदिने'), findsOneWidget);
  });

  testWidgets('a problem is sent on WhatsApp, or shows the number to call', (tester) async {
    String? opened;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      opened = (call.arguments as Map)['url'] as String;
      return false; // Nothing on this phone opens it.
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );

    Future<void> show(String phone) => tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: Scaffold(body: SupportCard(phone: phone)),
      ),
    );
    await show('');
    expect(find.text('समस्या पठाउने'), findsNothing);
    await show('9800000000');
    await tester.tap(find.text('समस्या पठाउने'));
    await tester.pumpAndSettle();
    final uri = Uri.parse(opened!);
    expect('${uri.origin}${uri.path}', 'https://wa.me/9779800000000');
    expect(uri.queryParameters['text'], startsWith('Byapar ${SupportCard.version}'));
    expect(find.textContaining('९८००००००००'), findsOneWidget);
  });

  testWidgets('the owner turns off what he does not want on bills', (tester) async {
    Json? sent;
    final client = MockClient((request) async {
      sent = jsonDecode(request.body) as Json;
      return http.Response('{}', 200);
    });
    tester.view.physicalSize = const Size(1200, 5000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: BusinessScreen(
          api: Api(client: client),
          business: const {
            'name': 'Byapar',
            'address': 'Butwal',
            'phone': '',
            'pan': '123456789',
            'vatRegistered': true,
            'vatRate': 13,
            'photo': null,
            'billHides': ['code'],
          },
        ),
      ),
    );
    expect(find.textContaining('लेखापाललाई'), findsNothing);
    await tester.tap(find.text('PAN / VAT नम्बर'));
    await tester.tap(find.text('सामानको कोड')); // back on
    await tester.pumpAndSettle();
    expect(find.textContaining('लेखापाललाई'), findsOneWidget);
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(sent!['billHides'], ['pan']);
  });

  testWidgets('an owner opens a business, switches, and each request says which one it is for', (
    tester,
  ) async {
    var mine = '[]';
    final asked = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      final business = request.headers['x-business'];
      asked.add('$path $business');
      if (business == '3') return http.Response('{"error":"not_your_business"}', 403);
      return http.Response(switch (path) {
        '/me/businesses' => mine,
        '/business' => '{"name":"Shop $business","photo":null,"ownsSeveral":true}',
        '/login' => '{"token":"t","role":"owner"}',
        _ => '[]',
      }, 200);
    });
    final push = _FakePush();
    Future<void> start(Map<String, String> saved) async {
      FlutterSecureStorage.setMockInitialValues(saved);
      await tester.pumpWidget(
        ByaparApp(
          key: UniqueKey(),
          api: Api(client: client),
          push: push,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    // None yet: he is told, and can sign out. The business of an earlier sign-in is forgotten.
    await start({'business': '9'});
    await tap(find.text('भित्र जानुहोस्'));
    expect(find.textContaining('कुनै व्यवसाय छैन'), findsOneWidget);
    expect(asked, ['/login null', '/me/businesses null']);
    await tap(find.text('बाहिर निस्कने'));
    await tap(find.text('हो, निस्कने'));
    expect(find.text('भित्र जानुहोस्'), findsOneWidget);

    // Only one: opened without asking.
    mine = '[{"id":1,"name":"Shop 1"}]';
    await start({'token': 't', 'role': 'owner'});
    expect(find.text('Shop 1'), findsOneWidget);
    expect(asked, contains('/attendance 1'));

    // One that is no longer his: he chooses again.
    mine = '[{"id":1,"name":"Shop 1"},{"id":2,"name":"Shop 2"}]';
    await start({'token': 't', 'role': 'owner', 'business': '3'});
    expect(find.text('स्टक'), findsNothing);
    await tap(find.text('Shop 1'));
    expect(find.text('स्टक'), findsOneWidget);

    asked.clear();
    await tap(find.byTooltip('मेनु'));
    await tap(find.text('अर्को व्यवसाय खोल्ने'));
    await tap(find.text('Shop 2'));
    expect(find.text('Shop 2'), findsOneWidget);
    expect(asked, contains('/attendance 2'));
    expect(asked.where((a) => a.endsWith(' 1')), isEmpty);

    // A notification of the same business opens at once, and one of the other asks before it closes screens.
    push.onOpened({'open': 'attendance', 'business': '2'});
    await tester.pumpAndSettle();
    expect(find.byType(AttendanceScreen), findsOneWidget);
    asked.clear();
    push.onOpened({'open': 'receive', 'business': '1'});
    await tester.pumpAndSettle();
    await tap(find.text('होइन'));
    expect(find.byType(AttendanceScreen), findsOneWidget);
    push.onOpened({'open': 'receive', 'business': '1'});
    await tester.pumpAndSettle();
    await tap(find.text('हो, जाने'));
    expect(find.byType(DuesScreen), findsOneWidget);
    expect(find.byType(AttendanceScreen, skipOffstage: false), findsNothing);
    expect(asked.where((a) => a.endsWith(' 2')), isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Shop 1'), findsOneWidget);

    // Remembered the next time.
    expect(await const FlutterSecureStorage().read(key: 'business'), '1');
  });

  test('a sign-out without a connection reaches the server later, and not the next sign-in', () async {
    FlutterSecureStorage.setMockInitialValues({'token': 'old', 'role': 'owner'});
    const storage = FlutterSecureStorage();
    var offline = true;
    final ended = <String?>[];
    final client = MockClient((request) async {
      if (offline) throw http.ClientException('offline');
      if (request.url.path == '/login') return http.Response('{"token":"new","role":"owner"}', 200);
      ended.add(request.headers['authorization']);
      return http.Response('{"error":"signed_out"}', 401); // Ended meanwhile: also done.
    });
    final api = Api(client: client);
    await api.restore();
    await api.endSession();
    await pumpEventQueue();
    expect(await storage.read(key: 'token'), null);
    expect(await storage.read(key: 'ended'), 'old');

    offline = false;
    await api.login('9800000000', '123456');
    await pumpEventQueue();
    expect(ended, ['Bearer old']);
    expect(await storage.read(key: 'ended'), null);
    expect(await storage.read(key: 'token'), 'new');
  });

  test('a save that is still running stays with its business', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final sent = <String?>[];
    var signedOut = false;
    final first = Api(
      client: MockClient((request) async {
        sent.add(request.headers['x-business']);
        return http.Response('{"error":"signed_out"}', 401);
      }),
    ).forBusiness(1)..onSignedOut = () => signedOut = true;
    final second = first.forBusiness(2);
    await expectLater(first.get('/parties'), throwsA(isA<ApiException>()));
    expect(signedOut, false);
    await expectLater(second.get('/parties'), throwsA(isA<ApiException>()));
    expect(signedOut, true);
    expect(sent, ['1', '2']);
  });

  testWidgets('the owner gives an employee a login and takes it away', (tester) async {
    final sent = <String>[];
    final client = MockClient((request) async {
      if (request.method != 'GET') {
        sent.add('${request.url.path} ${request.body}');
        return http.Response('{"id":"1"}', 200);
      }
      return http.Response(
        '[{"id":1,"name":"Ram","phone":"9811111111","dailyRate":1200,"openingBalance":0,'
        '"active":true,"loginPhone":null}]',
        200,
      );
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EmployeesScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Ram');
    await tap('एप चलाउन दिने');
    await tester.enterText(find.byType(TextField).at(1), '१२३');
    await tap('सेभ गर्नुहोस्');
    expect(sent, isEmpty);
    await tester.enterText(find.byType(TextField).at(1), '१२३४५६');
    await tap('सेभ गर्नुहोस्');
    expect(sent, ['/employees/1/login {"phone":"9811111111","pin":"123456"}']);
    await tap('एपको लगइन: 9811111111');
    await tap('लगइन हटाउने');
    await tap('हो, हटाउने');
    expect(sent.last, startsWith('/employees/1/login/remove'));
    expect(find.text('एप चलाउन दिने'), findsOneWidget);
  });

  testWidgets('an employee changes the PIN only when both new ones match', (tester) async {
    String? sent;
    final client = MockClient((request) async {
      sent = '${request.url.path} ${request.body}';
      return http.Response('{"error":"wrong_pin"}', 400);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: ChangePinScreen(api: Api(client: client)),
      ),
    );
    Future<void> save(List<String> pins) async {
      for (final (i, pin) in pins.indexed) {
        await tester.enterText(find.byType(TextField).at(i), pin);
      }
      await tester.tap(find.text('सेभ गर्नुहोस्'));
      await tester.pumpAndSettle();
    }

    await save(['१११११', '२२२२२२', '२२२२२३']);
    expect(find.text('नयाँ पिन दुई ठाउँमा एउटै भएन'), findsOneWidget);
    expect(sent, null);
    await save(['१११११', '२२२२२२', '२२२२२२']);
    expect(sent, '/me/pin {"oldPin":"11111","pin":"222222"}');
    expect(find.textContaining('अहिलेको पिन मिलेन'), findsOneWidget); // and he can try again
  });

  testWidgets('an employee asks for an advance, and a retry sends the same id', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response(
          sent.length < 2 ? '[]' : '[{"id":"r1","amount":5000,"note":"","askedOn":"2026-12-29","answer":null,"given":null}]',
          200,
        );
      }
      sent.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (sent.length == 1) throw http.ClientException('no signal');
      return http.Response('{"id":"r1"}', 201);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EmployeeHomeScreen(api: Api(client: client)),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('पेस्की');
    await tap('पेस्की माग्ने');
    await tap('माग पठाउने');
    expect(find.text('रकम लेख्नुहोस्'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '५०००');
    await tap('माग पठाउने');
    expect(sent, isEmpty);
    await tap('हो, माग्ने');
    await tap('माग पठाउने');
    await tap('हो, माग्ने');
    expect(sent.map((r) => r['amount']), [5000, 5000]);
    expect(sent[0]['id'], sent[1]['id']);
    expect(find.text('जवाफ आएको छैन'), findsOneWidget);
    expect(find.text('पेस्की माग्ने'), findsNothing); // one at a time
    expect(find.text('माग फिर्ता लिने'), findsOneWidget);
  });

  testWidgets('the owner sees who asked, and can give less', (tester) async {
    String? sent;
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent = '${request.url.path} ${request.body}';
        return http.Response('{"id":"r1"}', 200);
      }
      return http.Response(
        request.url.path == '/advance-requests'
            ? '[{"id":"r1","employeeId":1,"name":"Ram","amount":5000,"note":"Doctor","askedOn":"2026-12-29",'
                  '"answer":${sent == null ? 'null,"given":null' : '"given","given":3000'},"givenSince":700}]'
            : '[]',
        200,
      );
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: HomeScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.text('1'), findsOneWidget); // on the card
    await tap('पेस्कीको माग');
    expect(find.text('Doctor'), findsOneWidget);
    expect(find.textContaining('रु ७०० पेस्की दिइसक्नुभयो'), findsOneWidget);
    await tap('पैसा दिएँ');
    expect(find.textContaining('पेस्की रु ५,०००'), findsOneWidget); // all of it, without typing
    await tester.tapAt(Offset.zero); // closes the question
    await tester.pumpAndSettle();
    expect(sent, null);
    await tap('कम दिएँ');
    await tester.enterText(find.byType(TextField), '६०००');
    await tap('ठीक छ');
    expect(find.text('हो, दिएँ'), findsNothing); // more than asked
    await tester.enterText(find.byType(TextField), '३०००');
    await tap('ठीक छ');
    expect(sent, null);
    await tap('हो, दिएँ');
    expect(sent, '/advance-requests/r1/give {"amount":3000.0}');
    expect(find.text('दिएको रु ३,०००'), findsOneWidget);
    expect(find.text('पैसा दिएँ'), findsNothing);
  });

  testWidgets('notifications follow the sign-in and open the requests', (tester) async {
    final sent = <String>[];
    String? salaryFrom;
    final client = MockClient((request) async {
      if (request.url.path == '/me/month') salaryFrom = request.url.queryParameters['from'];
      if (['/me/push', '/logout'].contains(request.url.path)) {
        sent.add('${request.url.path} ${request.headers['authorization']} ${request.body}');
      }
      return http.Response(switch (request.url.path) {
        '/login' => '{"token":"t2","role":"employee"}',
        '/me/month' =>
          '{"salary":{"due":0,"carried":0,"overtime":0,"hours":0,"earned":0,"advance":0,'
              '"paid":0},"days":[],"payments":[]}',
        _ => '[]',
      }, 200);
    });
    FlutterSecureStorage.setMockInitialValues({'token': 't', 'role': 'employee'});
    final push = _FakePush();
    await tester.pumpWidget(
      ByaparApp(
        api: Api(client: client),
        push: push,
      ),
    );
    await tester.pumpAndSettle();
    push.onId('phone');
    await tester.pumpAndSettle();
    expect(sent, ['/me/push Bearer t {"id":"phone","english":false}']);

    push.onMessage('जवाफ आयो', {'open': 'advances'});
    await tester.pumpAndSettle();
    await tester.tap(find.text('हेर्ने'));
    await tester.pumpAndSettle();
    expect(find.text('पेस्की माग्ने'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Salary opens the month it was for, not this one.
    push.onOpened({'open': 'salary', 'from': '2026-10-18'});
    await tester.pumpAndSettle();
    expect(find.text('मेरो तलब'), findsOneWidget);
    expect(salaryFrom, '2026-10-18');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('मेनु'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('बाहिर निस्कने'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हो, निस्कने'));
    await tester.pumpAndSettle();
    expect(sent.last, '/logout Bearer t {}');
    push.onOpened({'open': 'advances'}); // Signed out: nothing to show.
    await tester.pumpAndSettle();
    await tester.tap(find.text('भित्र जानुहोस्'));
    await tester.pumpAndSettle();
    expect(sent.last, '/me/push Bearer t2 {"id":"phone","english":false}');
    expect(push.starts, 1);
  });

  testWidgets('an advance is confirmed, and a retry sends the same id', (tester) async {
    final sent = <Map<String, dynamic>>[];
    var reply = http.Response('{"error":"server"}', 500);
    final client = MockClient((request) async {
      if (request.method == 'PUT') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return reply;
      }
      if (request.url.path == '/projects') return http.Response('[]', 200);
      final given = reply.statusCode == 200 ? 800 : 300;
      return http.Response(
        '[{"employeeId":1,"name":"Ram","hours":0,"advanceToday":$given},'
        '{"employeeId":2,"name":"Sita","hours":4,"advanceToday":0}]',
        200,
      );
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: AttendanceScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.text('आधा दिन'), findsNothing);
    expect(find.text('४ घण्टा'), findsOneWidget); // A half day saved earlier.
    expect(find.textContaining('रु ३०० दिइसकेको'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'abc');
    await tester.pump();
    await tap('सेभ गर्नुहोस्');
    expect(find.text('Ram: पेस्कीको रकम मिलेन'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '५००');
    await tap('सेभ गर्नुहोस्');
    expect(find.textContaining('Ram: रु ५००'), findsOneWidget);
    await tap('होइन');
    expect(sent, isEmpty);
    await tap('सेभ गर्नुहोस्');
    await tap('हो, दिएँ');
    reply = http.Response('{"saved":2}', 200);
    await tap('सेभ गर्नुहोस्');
    await tap('हो, दिएँ');

    final [first, second] = [for (final body in sent) (body['entries'] as List).first['advance']];
    expect(first['amount'], 500);
    expect(second, first);
    expect((sent.last['entries'] as List).last.containsKey('advance'), false);
    // Saved: it counts as given and the field is empty again.
    expect(find.textContaining('रु ८०० दिइसकेको'), findsOneWidget);
    expect(find.text('५००'), findsNothing);
  });

  testWidgets('missing attendance is pointed out from 6 pm', (tester) async {
    var hours = 'null';
    final client = MockClient(
      (request) async => http.Response(
        request.url.path == '/attendance' ? '[{"employeeId":1,"name":"Ram","hours":$hours}]' : '[]',
        200,
      ),
    );
    Future<void> show(int hour, int minute) async {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: appTheme,
          home: HomeScreen(
            api: Api(client: client),
            now: () => NepaliDateTime(2083, 9, 14, hour, minute),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(17, 59);
    expect(find.text('हाजिरी बाँकी'), findsNothing);
    await show(18, 0);
    expect(find.text('हाजिरी बाँकी'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    hours = '0'; // Everyone absent is saved too.
    await show(20, 0);
    expect(find.text('हाजिरी बाँकी'), findsNothing);
  });

  testWidgets('the language can be changed before signing in', (tester) async {
    addTearDown(() => isEnglish.value = false);
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(
      ByaparApp(api: Api(client: MockClient((_) async => http.Response('[]', 200)))),
    );
    await tester.pumpAndSettle();
    expect(find.text('भित्र जानुहोस्'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '9800000000');
    await tester.tap(find.byTooltip('Change to English'));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('9800000000'), findsOneWidget); // typed work stays
  });

  testWidgets('the language changes on every open screen, and is kept', (tester) async {
    addTearDown(() => isEnglish.value = false);
    FlutterSecureStorage.setMockInitialValues({'token': 't', 'role': 'owner', 'business': '1'});
    final pushed = <String>[];
    final client = MockClient((request) async {
      if (request.url.path == '/me/push') pushed.add(request.body);
      return http.Response(switch (request.url.path) {
        '/business' => '{"name":"Palpa Furniture","photo":null}',
        '/me/profile' => '{"name":"Prem","phone":"9800000000"}',
        '/parties' => '[{"balance":123456}]',
        _ => '[]',
      }, 200);
    });
    final push = _FakePush();
    await tester.pumpWidget(
      ByaparApp(
        api: Api(client: client),
        push: push,
      ),
    );
    await tester.pumpAndSettle();
    push.onId('phone');
    expect(find.text('Palpa Furniture'), findsOneWidget);
    await tester.tap(find.byTooltip('Change to English'));
    await tester.pumpAndSettle();
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Rs 1,23,456'), findsOneWidget);

    // From a screen above it, both follow.
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('नेपाली'));
    await tester.pumpAndSettle();
    expect(find.text('सेटिङ'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Change PIN'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Attendance'), findsOneWidget);
    expect(pushed.last, '{"id":"phone","english":true}');

    isEnglish.value = false;
    await loadLanguage();
    expect(isEnglish.value, true);
  });

  test('the letters of a code come from the name, and are not used twice', () {
    String kind(String name, [Set<String> used = const {}]) =>
        suggestLetters(name, used, isKind: true);
    expect([kind('Bench'), kind('सोफा'), kind('दराज (Cupboard)')], ['BE', 'SO', 'DR']);
    expect(kind('Bench', {'BE'}), 'BN');
    expect(kind('Bo', {'BO'}), 'BA');
    expect([kind(''), kind('१२')], ['', '']);
    expect(suggestLetters('रातो', {}, isKind: false), 'R');
    expect(suggestLetters('Blue', {'B', 'BL'}, isKind: false), 'BU');
  });

  testWidgets('a new kind gets letters that he can change, and is chosen', (tester) async {
    final sent = <String>[];
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        sent.add(request.body);
        return sent.length == 1
            ? http.Response('{"error":"option_taken"}', 409)
            : http.Response('{"id":9,"type":"kind","name":"Bench","letters":"BNC"}', 201);
      }
      return http.Response(
        request.url.path == '/products'
            ? '[]'
            : '[{"id":1,"type":"kind","name":"Bed","letters":"BE"}]',
        200,
      );
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: StockItemFormScreen(api: Api(client: client), isMaterial: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'के हो?'), 'Bench');
    await tester.pumpAndSettle();
    await tester.tap(find.text('नयाँ किसिम थप्ने'));
    await tester.pumpAndSettle();
    Future<void> save() async {
      await tester.tap(find.widgetWithText(FilledButton, 'सेभ गर्नुहोस्').last);
      await tester.pumpAndSettle();
    }

    expect(find.text('BN'), findsOneWidget); // BE is the bed's.
    await save();
    expect(find.textContaining('यो नाम वा कोड पहिल्यै छ'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'कोडका अक्षर'), 'bnc');
    await save();
    expect(jsonDecode(sent.last), {'type': 'kind', 'name': 'Bench', 'letters': 'BNC'});
    expect(find.widgetWithText(TextField, 'Bench'), findsOneWidget);
  });

  testWidgets('a new employee can get a login at once', (tester) async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      sent.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response('{"error":"phone_taken"}', 409);
    });
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EmployeeForm(api: Api(client: client)),
      ),
    );
    Future<void> type(String label, String value) =>
        tester.enterText(find.widgetWithText(TextField, label), value);
    Future<void> save() async {
      await tester.tap(find.text('सेभ गर्नुहोस्'));
      await tester.pumpAndSettle();
    }

    await type('नाम', 'Gita');
    await type('दिनको ज्याला (८ घण्टा)', '९००');
    await type('एप चलाउने पिन, ६ अंक (नराखे पनि हुन्छ)', '१२३४५६');
    await save();
    expect(sent, isEmpty); // A login needs a phone number.
    await type('फोन (नलेखे पनि हुन्छ)', '९८११११११११');
    await save();
    expect([sent.single['phone'], sent.single['pin']], ['9811111111', '123456']);
    expect(find.textContaining('अर्कैको लगइनमा छ'), findsOneWidget); // and he can try again
    await save();
    expect(sent.last['requestId'], isNotNull);
    expect(sent.last['requestId'], sent.first['requestId']); // so that they are not added twice
  });

  testWidgets('nothing is cut off on a small phone with large text', (tester) async {
    addTearDown(() => isEnglish.value = false);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final client = MockClient(
      (request) async => http.Response(switch (request.url.path) {
        '/business' => '{"name":"Shree Palpa Furniture Udyog","photo":null}',
        '/parties' =>
          '[{"id":1,"name":"Hotel Annapurna Palace","phone":"9800000000","balance":12345678},'
              '{"id":2,"name":"Shyam","phone":"","balance":-9876543}]',
        '/reminders' =>
          '[{"id":"r1","kind":"receive","amount":12345678,"date":"2020-01-01","note":"After Tihar",'
              '"partyId":1,"partyName":"Hotel Annapurna Palace","phone":"9800000000"}]',
        '/attendance' =>
          '[{"employeeId":1,"name":"Ram Bahadur Thapa Magar","hours":null,"advanceToday":5000}]',
        '/product-options' => '[]',
        '/me/businesses' =>
          '[{"id":1,"name":"Shree Palpa Furniture Udyog"},{"id":2,"name":"Butwal"}]',
        _ => '[]',
      }, 200),
    );
    final api = Api(client: client);
    for (final english in [false, true]) {
      isEnglish.value = english;
      for (final screen in [
        HomeScreen(api: api, now: () => NepaliDateTime(2083, 9, 14, 19)),
        BusinessPickerScreen(api: api),
        DuesScreen(api: api, receive: true),
        EntryFormScreen(api: api, kind: 'received', later: true),
        AttendanceScreen(api: api),
        EmployeeForm(api: api),
        ProjectFormScreen(api: api),
        StockItemFormScreen(api: api, isMaterial: false),
        StockScreen(api: api),
        ProductGalleryScreen(
          api: api,
          index: 0,
          products: const [
            {
              'id': 1,
              'name': 'Royal Sofa with carved arms and a high back',
              'code': 'SO3W24',
              'size': '7x4',
              'price': 1234567,
              'photo': null,
              'parts': 1234,
              'joined': 1234,
              'painted': 1234,
              'projects': <Json>[],
              'delivered': 1234,
            },
          ],
        ),
      ]) {
        await tester.pumpWidget(MaterialApp(key: UniqueKey(), theme: appTheme, home: screen));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), null, reason: '$screen, English: $english');
      }
    }
  });

  test('the call button dials the number however it was written', () {
    String? tel(String phone) => CallButton.uri(phone)?.toString();
    expect(tel('९८००-०००००१'), 'tel:9800000001');
    expect(tel('+977 9800000001 / 071-520000'), 'tel:+9779800000001');
    expect([tel(''), tel('छैन')], [null, null]);
  });

  testWidgets('home opens what is behind each figure, and shows the money planned for today', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    final sent = <(String, Map<String, dynamic>)>[];
    final client = MockClient((request) async {
      if (request.method != 'GET') {
        sent.add((
          '${request.method} ${request.url.path}',
          jsonDecode(request.body) as Map<String, dynamic>,
        ));
        return http.Response('{"id":"x"}', 201);
      }
      String plan(String id, String kind, String date, String name) =>
          '{"id":"$id","kind":"$kind","amount":500,"date":"$date","note":"Note $id",'
          '"partyId":7,"partyName":"$name","phone":"9800000001"}';
      return http.Response(switch (request.url.path) {
        '/parties' => '[{"id":7,"name":"Hari","phone":"","balance":900},{"id":8,"name":"Shyam","phone":"","balance":-40}]',
        '/reminders' =>
          '[${plan('r1', 'receive', '2020-01-01', 'Hari')},${plan('r2', 'pay', apiDate(today), 'Shyam')},'
              '${plan('r3', 'receive', apiDate(addDays(today, 5)), 'Gita')}]',
        '/business' => '{"name":"","photo":null}',
        _ => '[]',
      }, 200);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: HomeScreen(api: Api(client: client)),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    expect(find.text('Hari सँग रु ५०० माग्ने'), findsOneWidget);
    expect(find.text('Shyam लाई रु ५०० दिने'), findsOneWidget);
    expect(find.textContaining('Note r1'), findsOneWidget);
    expect(find.textContaining('मिति नाघ्यो'), findsOneWidget);
    expect(find.textContaining('Gita'), findsNothing); // not yet
    expect(find.byTooltip('फोन गर्ने'), findsNWidgets(2));

    await tap('आज काममा');
    expect(find.byType(AttendanceScreen), findsOneWidget);
    await back();
    expect(find.text('जवाफ दिन बाँकी माग'), findsNothing); // the button below has the count
    await tap('दिनु छ');
    expect(find.text('Shyam'), findsOneWidget);
    expect(find.text('Hari'), findsNothing);
    await back();
    await tap('पाउनु छ');
    expect(find.text('Hari'), findsOneWidget);
    expect(find.text('Shyam'), findsNothing);
    expect(find.textContaining('Gita'), findsOneWidget);

    // Money that came on a planned date.
    await tester.tap(find.text('पैसा पाएको').first);
    await tester.pumpAndSettle();
    expect(find.text('पछि पाउने'), findsNothing);
    await tap('सेभ गर्नुहोस्');
    await tap('हो, ठीक छ');
    expect(sent.last.$1, 'POST /entries');
    expect(
      [sent.last.$2['reminderId'], sent.last.$2['kind'], sent.last.$2['amount']],
      ['r1', 'received', 500],
    );

    await tester.tap(find.text('मिति फेर्ने').first);
    await tester.pumpAndSettle();
    await tap('७ दिनपछि');
    await tap('यही मिति राख्ने');
    await tap('हो, ठीक छ');
    expect(sent.last.$1, 'PATCH /reminders/r1');
    expect(sent.last.$2, {'date': apiDate(addDays(today, 7))});
  });

  testWidgets('money for a later day is planned, not recorded', (tester) async {
    final sent = <(String, Map<String, dynamic>)>[];
    final client = MockClient((request) async {
      sent.add((request.url.path, jsonDecode(request.body) as Map<String, dynamic>));
      return http.Response('{"id":"x"}', 201);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: EntryFormScreen(
          api: Api(client: client),
          kind: 'paid',
          party: const {'id': 7, 'name': 'Shyam'},
        ),
      ),
    );
    await tester.tap(find.text('पछि दिने'));
    await tester.pumpAndSettle();
    expect(find.text('बिलको फोटो थप्ने'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '२०००');
    await tester.ensureVisible(find.text('१५ दिनपछि'));
    await tester.tap(find.text('१५ दिनपछि'));
    await tester.pump();
    await tester.tap(find.text('सेभ गर्नुहोस्'));
    await tester.pumpAndSettle();
    expect(find.textContaining('हिसाब फेरिँदैन'), findsOneWidget);
    await tester.tap(find.text('हो, ठीक छ'));
    await tester.pumpAndSettle();
    final (path, body) = sent.single;
    expect(path, '/reminders');
    expect(
      [body['partyId'], body['kind'], body['amount'], body['date']],
      [7, 'pay', 2000, apiDate(addDays(today, 15))],
    );
  });

  testWidgets('buttons are at least 52dp high', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme,
        home: Scaffold(
          body: Column(
            children: [
              FilledButton(onPressed: () {}, child: const Text('क')),
              OutlinedButton(onPressed: () {}, child: const Text('क')),
              TextButton(onPressed: () {}, child: const Text('क')),
              SegmentedButton(
                segments: const [
                  ButtonSegment(value: 1, label: Text('क')),
                  ButtonSegment(value: 2, label: Text('ख')),
                ],
                selected: const {1},
              ),
            ],
          ),
        ),
      ),
    );
    for (final type in [FilledButton, OutlinedButton, SegmentedButton<int>]) {
      expect(tester.getSize(find.byType(type)).height, greaterThanOrEqualTo(52), reason: '$type');
    }
  });
}
