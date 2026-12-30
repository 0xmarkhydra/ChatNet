import 'package:flutter/material.dart';

/// A community date ("2026-12-26") in the app language; empty stays empty.
String hubDay(BuildContext context, Object? value) {
  final text = value?.toString() ?? '';
  final day = DateTime.tryParse(text);
  return day == null
      ? text
      : MaterialLocalizations.of(context).formatCompactDate(day);
}
