import '../../../models/json_readers.dart';

/// Keep first-seen rows in wire order without changing any row's payload.
/// The caller owns the raw page cursor and its endpoint-specific ID policy.
List<JsonMap> uniqueFeedPageRows(
  Iterable<JsonMap> page, {
  Iterable<JsonMap> existing = const [],
  bool Function(Object?)? acceptsId,
}) {
  final seen = <Object?>{for (final row in existing) row['id']};
  if (acceptsId == null) {
    return [
      for (final row in page)
        if (seen.add(row['id'])) row,
    ];
  }
  return [
    for (final row in page)
      if (acceptsId(row['id']) && seen.add(row['id'])) row,
  ];
}

/// Keep the accepted snapshot when it does not contain the updated ID.
/// Copy once on the first match, then replace all matching entries in order.
List<JsonMap> replaceFeedRows(List<JsonMap> rows, JsonMap updated) {
  final id = updated['id'];
  List<JsonMap>? result;
  for (var i = 0; i < rows.length; i++) {
    if (rows[i]['id'] != id) continue;
    result ??= List<JsonMap>.of(rows);
    result[i] = updated;
  }
  return result ?? rows;
}
