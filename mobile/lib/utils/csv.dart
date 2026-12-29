import 'dart:convert';

import 'package:share_plus/share_plus.dart';

/// Text such as 0012 or 12-5, which Excel would otherwise change to a number or a date.
class CsvText {
  const CsvText(this.text);
  final String text;
}

/// A table that Excel can open.
String csv(List<List<Object?>> rows) {
  String cell(Object? value) {
    if (value == null) return '';
    if (value is num) return '$value';
    if (value is CsvText) {
      // Written as the formula ="0012", with every quote doubled once for Excel and once for the file.
      final formula = '="${value.text.replaceAll('"', '""')}"';
      return '"${formula.replaceAll('"', '""')}"';
    }
    var text = '$value';
    // Excel runs text that starts with one of these as a formula.
    if (text.startsWith(RegExp(r'[=+\-@\t\r]'))) text = "'$text";
    return '"${text.replaceAll('"', '""')}"';
  }

  return rows.map((row) => '${row.map(cell).join(',')}\r\n').join();
}

/// With dots, because Excel would read 2083-09-13 as an English date.
String csvDate(String nepaliDate) => nepaliDate.replaceAll('-', '.');

/// Hands the table to Android as a file, to send by WhatsApp or email.
Future<void> shareCsv(String name, List<List<Object?>> rows) => SharePlus.instance.share(
  ShareParams(
    // The mark at the start tells Excel that the file is UTF-8.
    files: [XFile.fromData(utf8.encode('\uFEFF${csv(rows)}'), mimeType: 'text/csv')],
    fileNameOverrides: ['$name.csv'],
  ),
);
