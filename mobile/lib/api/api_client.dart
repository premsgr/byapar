import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../utils/language.dart';

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  ApiException(this.code);
  final String code;

  @override
  String toString() => switch (code) {
    'offline' => tr('इन्टरनेट चलेन। फेरि प्रयास गर्नुहोस्।', 'No internet connection. Try again.'),
    'wrong_login' => tr(
      'फोन नम्बर वा पिन मिलेन। ५ पटक गलत भए केही समय बन्द हुन्छ, हरेक पटक झन् लामो।',
      'Wrong phone number or PIN. After 5 wrong tries you have to wait, longer each time.',
    ),
    'wrong_pin' => tr(
      'अहिलेको पिन मिलेन। ५ पटक गलत भए केही समय बन्द हुन्छ, हरेक पटक झन् लामो।',
      'Wrong current PIN. After 5 wrong tries you have to wait, longer each time.',
    ),
    'signed_out' => tr('फेरि भित्र जानुहोस्।', 'Please sign in again.'),
    'future_date' => tr('भोलि वा पछिको मिति राख्न मिल्दैन।', 'The date cannot be after today.'),
    'past_date' => tr('बितेको मिति राख्न मिल्दैन।', 'The date cannot be in the past.'),
    'unknown_reminder' => tr(
      'यो राखेको मिति हटिसकेको छ। पछाडि गएर फेरि हेर्नुहोस्।',
      'This planned date is already closed. Go back and look again.',
    ),
    'more_than_due' => tr('यो रकम दिन बाँकी भन्दा बढी छ।', 'This is more than what is owed.'),
    'already_saved' => tr(
      'अघिल्लो रकम सेभ भइसकेको छ। हिसाब हेरेर मात्र फेरि राख्नुहोस्।',
      'The earlier amount is already saved. Check the balance before entering it again.',
    ),
    'settled_too_much' => tr(
      'अहिलेको रकम जम्मा रकमभन्दा बढी भयो।',
      'The amount paid now is more than the total.',
    ),
    'name_taken' => tr(
      'यो नाम पहिल्यै छ। ठाउँ वा थर थपेर लेख्नुहोस्।',
      'This name is already used. Add a place or surname to it.',
    ),
    'item_taken' => tr(
      'यो नाम पहिल्यै छ। अर्को नाम लेख्नुहोस्।',
      'This name is already used. Enter another one.',
    ),
    'option_taken' => tr(
      'यो नाम वा कोड पहिल्यै छ। अर्को राख्नुहोस्।',
      'This name or code is already used. Choose another one.',
    ),
    'not_enough' => tr(
      'त्यति छैन। गन्ती हेरेर फेरि लेख्नुहोस्।',
      'There are not that many. Check the count and try again.',
    ),
    'moved_on' => tr(
      'यो अर्को चरणमा गइसक्यो वा प्रयोग भइसक्यो। पहिले त्यसपछिको लेखाइ रद्द गर्नुहोस्।',
      'This has already moved on or been used. Cancel the later record first.',
    ),
    'billed' => tr(
      'यसको बिल बनिसक्यो। फेर्न पहिले त्यो बिल रद्द गर्नुहोस्।',
      'This already has a bill. Cancel the bill first to change it.',
    ),
    'code_used' => tr(
      'यो कोड बिलमा गइसक्यो। अब फेर्न मिल्दैन।',
      'This code is already on a bill and can no longer change.',
    ),
    'code_taken' => tr(
      'यो कोड अर्को सामानको हो। डिजाइन नं. फेर्नुहोस्।',
      'Another product has this code. Change the design no.',
    ),
    'sold_more' => tr(
      'ग्राहकको हिसाबमा बिलभन्दा बढी रकम चढेको छ। पहिले त्यो बेचेको रद्द गर्नुहोस्।',
      "The customer's balance already has more than the bill's total. Cancel that sale first.",
    ),
    'discount_too_much' => tr(
      'छुट जम्मा दामभन्दा कम हुनुपर्छ।',
      'The discount must be less than the total.',
    ),
    'discount_over_due' => tr(
      'छुट ग्राहकले तिर्न बाँकीभन्दा बढी भयो।',
      'The discount is more than what the customer has left to pay.',
    ),
    'wrong_day' => tr(
      'फोनको मिति मिलेन। फोनको मिति ठीक गरेर फेरि प्रयास गर्नुहोस्।',
      "The phone's date is wrong. Correct it and try again.",
    ),
    'phone_taken' => tr(
      'यो फोन नम्बर अर्कैको लगइनमा छ। अर्को नम्बर राख्नुहोस्।',
      "This phone number is already someone else's login. Use another one.",
    ),
    'already_asked' => tr(
      'तपाईंको एउटा माग पठाइसकेको छ। पछाडि गएर हेर्नुहोस्।',
      'You have already sent a request. Go back to see it.',
    ),
    'already_answered' => tr('यो मागको जवाफ दिइसकियो।', 'This request has already been answered.'),
    'owner_only' => tr('यो मालिकले मात्र हेर्न मिल्छ।', 'Only the owner can see this.'),
    'not_your_business' => tr(
      'यो व्यवसाय अब तपाईंको लगइनमा छैन।',
      'This business is no longer in your login.',
    ),
    'project_sold' => tr(
      'यो प्रोजेक्ट ग्राहकको हिसाबमा चढिसक्यो। ग्राहक फेर्न पहिले यसको बेचेको, पाएको पैसा र छुट रद्द गर्नुहोस्।',
      "This project is already in the customer's balance. Cancel its sale, payments and discounts first to change the customer.",
    ),
    _ => tr(
      'सेभ वा खोल्न सकिएन। फेरि प्रयास गर्नुहोस्।',
      'Could not save or open this. Try again.',
    ),
  };
}

class Api {
  Api({http.Client? client}) : _client = client ?? http.Client();

  static const _url = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:63000');
  static const _storage = FlutterSecureStorage();

  final http.Client _client;
  String? _token;

  /// Decides which home screen to show. What an employee may see is decided by the server.
  bool isEmployee = false;

  /// The business that every request is for. Null until the owner has chosen one, and for employees:
  /// the server knows theirs.
  int? get businessId => _businessId;
  int? _businessId;

  /// Called when he signs out, or the server no longer accepts the saved sign-in.
  void Function()? onSignedOut;

  /// Called when the owner chooses a business, or with null when he has to choose again.
  void Function(int? id)? onBusiness;

  /// The same sign-in for another business. This object keeps its own, so a save that is still running
  /// ends up in the business it was made for. What it hears from now on no longer matters to the app.
  Api forBusiness(int? id) {
    final next = Api(client: _client)
      .._token = _token
      .._businessId = id
      ..isEmployee = isEmployee
      ..onSignedOut = onSignedOut
      ..onBusiness = onBusiness;
    onSignedOut = null;
    onBusiness = null;
    // If this fails, he only has to choose again the next time.
    _storage.write(key: 'business', value: id?.toString()).ignore();
    return next;
  }

  Future<bool> restore() async {
    try {
      _token = await _storage.read(key: 'token');
      isEmployee = await _storage.read(key: 'role') == 'employee';
      _businessId = int.tryParse(await _storage.read(key: 'business') ?? '');
      _tellEnded().ignore();
    } catch (_) {
      _token = null; // Unreadable storage (such as a restored phone backup): sign in again.
    }
    return _token != null;
  }

  Future<void> login(String phone, String pin) async {
    _businessId = null;
    final result = await post('/login', {'phone': phone, 'pin': pin}) as Json;
    _token = result['token'] as String;
    isEmployee = result['role'] == 'employee';
    await _storage.delete(key: 'business');
    // The role first: a token without one would count as the owner's.
    await _storage.write(key: 'role', value: isEmployee ? 'employee' : 'owner');
    await _storage.write(key: 'token', value: _token);
    _tellEnded().ignore();
  }

  /// Where the server sends this sign-in's notifications, until it ends.
  Future<void> setPushId(String id) => put('/me/push', {'id': id, 'english': isEnglish.value});

  /// He signs out. He can do it without a connection too: the server is then told later.
  Future<void> endSession() async {
    await _storage.write(key: 'ended', value: _token);
    _tellEnded().ignore();
    await signOut();
  }

  /// Ends the last signed-out session on the server too, unless that is already done.
  Future<void> _tellEnded() async {
    final token = await _storage.read(key: 'ended');
    if (token == null) return;
    try {
      // Its own object, so that the answer never touches whoever is signed in by then.
      await (Api(client: _client).._token = token).post('/logout');
    } on ApiException catch (error) {
      if (error.code != 'signed_out') return; // Tried again when the app is next opened, or at a sign-in.
    }
    if (await _storage.read(key: 'ended') == token) await _storage.delete(key: 'ended');
  }

  /// Forgets the sign-in on this phone and goes back to the login screen.
  Future<void> signOut() async {
    _token = null;
    await _storage.delete(key: 'token');
    onSignedOut?.call();
  }

  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      _send('GET', path, query: query);
  Future<dynamic> post(String path, [Json body = const {}]) => _send('POST', path, body: body);
  Future<dynamic> put(String path, Json body) => _send('PUT', path, body: body);
  Future<dynamic> patch(String path, Json body) => _send('PATCH', path, body: body);

  Future<Uint8List> getBytes(String path) async =>
      (await _request('GET', path, timeout: _photoTimeout)).bodyBytes;

  /// The server reads the real type from the bytes, so PNG is fine too.
  Future<void> putPhoto(String path, Uint8List photo) =>
      _request('PUT', path, bytes: photo, contentType: 'image/jpeg', timeout: _photoTimeout);

  static const _photoTimeout = Duration(seconds: 90);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Json? body,
  }) async {
    final response = await _request(
      method,
      path,
      query: query,
      bytes: body == null ? null : utf8.encode(jsonEncode(body)),
    );
    final data = _decode(response);
    return data ?? (throw ApiException('server'));
  }

  dynamic _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Uint8List? bytes,
    String contentType = 'application/json',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final request = http.Request(method, Uri.parse('$_url$path').replace(queryParameters: query));
    if (_token != null) request.headers['authorization'] = 'Bearer $_token';
    if (_businessId != null) request.headers['x-business'] = '$_businessId';
    if (bytes != null) {
      request.headers['content-type'] = contentType;
      request.bodyBytes = bytes;
    }
    final http.Response response;
    try {
      response = await _client.send(request).then(http.Response.fromStream).timeout(timeout);
    } catch (_) {
      throw ApiException('offline');
    }
    if (response.statusCode < 300) return response;

    final data = _decode(response);
    final code = data is Json ? '${data['error']}' : 'server';
    // Not for an object that forBusiness has replaced: someone else may have signed in since.
    if (code == 'signed_out' && onSignedOut != null) await signOut();
    if (code == 'not_your_business') onBusiness?.call(null);
    throw ApiException(code);
  }
}

/// A random id for a payment, so sending it again after a bad connection is safe.
String newId() {
  final random = Random.secure();
  String hex(int bytes) =>
      List.generate(bytes, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  return '${hex(4)}-${hex(2)}-${hex(2)}-${hex(2)}-${hex(6)}';
}
