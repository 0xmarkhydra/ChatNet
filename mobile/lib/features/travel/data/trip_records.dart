import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../api.dart';

String _enc(Object? value) => Uri.encodeComponent('$value');

int asId(Object? value) => (value as num?)?.toInt() ?? 0;

/// Everything the expenses screen shows for one trip.
class TripLedger {
  const TripLedger({
    required this.people,
    required this.members,
    required this.expenses,
    required this.budgets,
    required this.balances,
    required this.settlements,
  });

  /// Known people by id, including friends who are not on the trip.
  final Map<int, Json> people;

  /// Ids that can pay or share a cost: the user and accepted members.
  final List<int> members;
  final List<Json> expenses, budgets, balances, settlements;
}

/// Server access for the money, documents and packing list of an own trip.
class TripRecords {
  TripRecords(this.api, Json trip)
    : _base = '/api/feed/travel/me/trips/${_enc(trip['id'])}';

  final Api api;
  final String _base;

  int get me => asId(api.user['id']);

  Future<Json> _get(String path) async =>
      object(await api.request('GET', path));

  Future<(List<Json>, Json)> _all(String path) async {
    final rows = <Json>[];
    late Json first;
    var offset = 0;
    while (true) {
      final page = await _get('$path?limit=100&offset=$offset');
      if (offset == 0) first = page;
      rows.addAll(objects(page['items']));
      final next = asId(page['nextOffset']);
      if (next <= offset) return (rows, first);
      offset = next;
    }
  }

  Future<TripLedger> ledger() async {
    final (people, (expenses, page), balances, (settlements, _)) = await (
      _people(),
      _all('$_base/expenses'),
      _get('$_base/balances'),
      _all('$_base/settlements'),
    ).wait;
    return TripLedger(
      people: people.$1,
      members: people.$2,
      expenses: expenses,
      budgets: objects(page['budgets']),
      balances: objects(balances['currencies']),
      settlements: settlements,
    );
  }

  /// The member list has usernames only, while money refers to user ids.
  Future<(Map<int, Json>, List<int>)> _people() async {
    final (memberRows, friendRows) = await (
      api.request('GET', '$_base/members'),
      api.request('GET', '/api/friends'),
    ).wait;
    final friends = objects(friendRows);
    final people = {
      for (final friend in friends) asId(friend['id']): friend,
      me: api.user,
    };
    final byName = {for (final f in friends) '${f['username']}': f};
    final accepted = objects(
      memberRows,
    ).where((m) => m['accepted'] == true).map((m) => '${m['username']}');
    final members = await Future.wait([
      for (final name in accepted)
        if (byName[name] case final friend?)
          Future.value(friend)
        else
          _get('/api/users/${_enc(name)}/profile'),
    ]);
    for (final member in members) {
      people[asId(member['id'])] = member;
    }
    return (people, [me, for (final m in members) asId(m['id'])]);
  }

  /// [body] keeps its id on a retry, so the server never stores it twice.
  Future<void> saveExpense(Json body, {required bool isNew}) => api.request(
    isNew ? 'POST' : 'PUT',
    isNew ? '$_base/expenses' : '$_base/expenses/${_enc(body['id'])}',
    body,
  );

  Future<void> deleteExpense(Json expense) => api.request(
    'DELETE',
    '$_base/expenses/${_enc(expense['id'])}?version=${expense['version']}',
  );

  Future<void> saveBudget(String currency, int amountMinor, int version) =>
      api.request('PUT', '$_base/budgets/$currency', {
        'amountMinor': amountMinor,
        'version': version,
      });

  Future<void> markSent(String id, int toUserId, int minor, String currency) =>
      api.request('POST', '$_base/settlements', {
        'id': id,
        'toUserId': toUserId,
        'amountMinor': minor,
        'currency': currency,
      });

  Future<void> changeSettlement(
    Json settlement, {
    required bool confirm,
  }) => api.request(
    'POST',
    '$_base/settlements/${_enc(settlement['id'])}/${confirm ? 'confirm' : 'cancel'}',
  );

  Future<void> message(String username, String text) async {
    final room = object(
      await api.request('POST', '/api/conversations/direct', {
        'username': username,
      }),
    );
    await api.request('POST', '/api/conversations/${room['id']}/messages', {
      'clientId': '${DateTime.now().microsecondsSinceEpoch}',
      'text': text,
    });
  }

  Future<List<Json>> documents() async => (await _all('$_base/documents')).$1;

  Future<void> saveDocument(
    Json body, {
    String? id,
    ({String name, Uint8List bytes})? file,
  }) async {
    final method = id == null ? 'POST' : 'PUT';
    final path = '$_base/documents${id == null ? '' : '/${_enc(id)}'}';
    if (file == null) {
      await api.request(method, path, body);
      return;
    }
    await _raw(
      method,
      path,
      // The server reads the metadata part before the file part.
      form: () => FormData.fromMap({
        'metadata': jsonEncode(body),
        'file': MultipartFile.fromBytes(file.bytes, filename: file.name),
      }),
    );
  }

  Future<void> deleteDocument(Json document) =>
      api.request('DELETE', '$_base/documents/${_enc(document['id'])}');

  Future<Uint8List> openFile(Json document) async {
    // Download links expire, so ask for a new one each time.
    final fresh = await _get('$_base/documents/${_enc(document['id'])}');
    final url = '${object(fresh['attachment'])['downloadUrl']}';
    // The request carries the session token: never leave our own API.
    if (!url.startsWith('/api/feed/travel/')) {
      throw const ApiError('Unexpected download address');
    }
    return Uint8List.fromList((await _raw('GET', url)).data ?? const []);
  }

  Future<Response<List<int>>> _raw(
    String method,
    String path, {
    FormData Function()? form,
  }) async {
    final epoch = api.generation;
    Future<Response<List<int>>> send() => api.dio.requestUri<List<int>>(
      api.uri(path),
      data: form?.call(),
      options: Options(
        method: method,
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        sendTimeout: form == null ? null : const Duration(seconds: 120),
        receiveTimeout: const Duration(seconds: 120),
        headers: {'Authorization': 'Bearer ${api.session?['token']}'},
      ),
    );
    try {
      var response = await send();
      if (response.statusCode == 401) {
        await api.refreshToken();
        if (epoch != api.generation) throw const ApiError('Session changed');
        response = await send();
      }
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw ApiError('Request failed ($status)', status);
      }
      return response;
    } on DioException {
      throw const ApiError('Connection failed');
    }
  }

  Future<List<Json>> packing() async =>
      objects((await _get('$_base/packing'))['items']);

  Future<void> savePacking(String id, Json body) =>
      api.request('PUT', '$_base/packing/${_enc(id)}', body);

  Future<void> deletePacking(String id) =>
      api.request('DELETE', '$_base/packing/${_enc(id)}');
}
