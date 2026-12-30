import 'package:nepali_utils/nepali_utils.dart';

import 'language.dart';

const _months = [
  'बैशाख', 'जेठ', 'असार', 'साउन', 'भदौ', 'असोज', //
  'कात्तिक', 'मंसिर', 'पुस', 'माघ', 'फागुन', 'चैत',
];
const _englishMonths = [
  'Baisakh', 'Jestha', 'Asar', 'Shrawan', 'Bhadra', 'Ashwin', //
  'Kartik', 'Mangsir', 'Poush', 'Magh', 'Falgun', 'Chaitra',
];

String _month(int month) => tr(_months[month - 1], _englishMonths[month - 1]);
Language get _language => isEnglish.value ? Language.english : Language.nepali;

final _number = NepaliNumberFormat('#,##,##0.##', Language.nepali);
final _englishNumber = NepaliNumberFormat('#,##,##0.##', Language.english);

String number(num value) => (isEnglish.value ? _englishNumber : _number).format(value);
String rupees(num value) => '$rupeeSign${number(value)}';

/// Before an amount he types.
String get rupeeSign => tr('रु ', 'Rs ');

String balanceLabel(num due) => due < 0
    ? tr('बढी लगेको ${rupees(-due)}', 'Overpaid ${rupees(-due)}')
    : tr('दिन बाँकी ${rupees(due)}', 'To pay ${rupees(due)}');

/// Reads an amount typed in Nepali or English digits. Null when it is not a number.
double? parseNumber(String text) => _number.tryParse(text.trim())?.toDouble();

/// Phone and PAN numbers may be typed in Nepali digits, but are stored in English ones.
String englishDigits(String text) =>
    text.replaceAllMapped(RegExp('[०-९]'), (m) => '${m[0]!.codeUnitAt(0) - '०'.codeUnitAt(0)}');

/// A bill number or date in the digits of the chosen language.
String localDigits(String text) => isEnglish.value ? text : _nepaliDigits(text);

String _nepaliDigits(String text) => text.replaceAllMapped(
  RegExp('[0-9]'),
  (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - '0'.codeUnitAt(0) + '०'.codeUnitAt(0)),
);

bool isPan(String text) => RegExp(r'^[0-9]{9}$').hasMatch(text);

/// Days are kept at midnight UTC so the phone's timezone can never shift them.
NepaliDateTime get today {
  final now = NepaliDateTime.nepalNow();
  return NepaliDateTime.utc(now.year, now.month, now.day);
}

NepaliDateTime addDays(NepaliDateTime day, int count) => day.add(Duration(days: count));

/// The English date the API stores, such as 2026-12-27.
String apiDate(NepaliDateTime day) => day.toDateTime().toIso8601String().substring(0, 10);

NepaliDateTime fromApiDate(String date) =>
    NepaliDateTime.fromDateTime(DateTime.parse('${date}T00:00:00Z'));

/// The Nepali date printed on a bill, such as 2083-09-13.
String nepaliDate(NepaliDateTime day) =>
    '${day.year}-${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}';

String dayLabel(NepaliDateTime day) =>
    '${_month(day.month)} ${number(day.day)}, ${day.format('EEEE', _language)}';

/// The heading of a calendar column, such as Sun.
String shortWeekday(NepaliDateTime day) => day.format('E', _language);

/// A stretch of days to show together: a month or a fiscal year.
abstract interface class Period {
  Period get previous;
  Period get next;
  bool get isCurrent;
  String get label;

  /// For the name of an exported file.
  String get fileName;
  Map<String, String> get range;
}

/// A Nepali fiscal year, from Shrawan to the end of Asar.
class FiscalYear implements Period {
  FiscalYear(this.year);
  FiscalYear.of(NepaliDateTime day) : this(day.month >= 4 ? day.year : day.year - 1);

  /// The year it starts in.
  final int year;

  String get _name => '$year/${'${(year + 1) % 100}'.padLeft(2, '0')}';

  @override
  FiscalYear get previous => FiscalYear(year - 1);
  @override
  FiscalYear get next => FiscalYear(year + 1);
  @override
  bool get isCurrent => year == FiscalYear.of(today).year;
  @override
  String get label => '${tr('आ.व.', 'FY')} ${localDigits(_name)}';
  @override
  String get fileName => 'fiscal-year-${_name.replaceAll('/', '-')}';
  @override
  Map<String, String> get range => {
    'from': apiDate(Month(year, 4).firstDay),
    'to': apiDate(Month(year + 1, 3).lastDay),
  };
}

/// A Nepali calendar month.
class Month implements Period {
  Month(this.year, this.month);
  Month.of(NepaliDateTime day) : this(day.year, day.month);

  final int year;
  final int month;

  NepaliDateTime get firstDay => NepaliDateTime.utc(year, month);
  NepaliDateTime get lastDay => NepaliDateTime.utc(year, month, firstDay.totalDays);
  @override
  Month get previous => Month.of(addDays(firstDay, -1));
  @override
  Month get next => Month.of(addDays(lastDay, 1));
  @override
  bool get isCurrent => year == today.year && month == today.month;

  @override
  String get label => '${_month(month)} ${localDigits('$year')}';
  @override
  String get fileName => '$year-${'$month'.padLeft(2, '0')}';
  @override
  Map<String, String> get range => {'from': apiDate(firstDay), 'to': apiDate(lastDay)};
}
