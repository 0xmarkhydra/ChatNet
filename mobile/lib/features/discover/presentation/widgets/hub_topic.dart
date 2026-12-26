import 'package:flutter/widgets.dart';

import '../../../../core/i18n/screen_messages.dart';
import '../../../../localization.dart';

/// Name of a topic: the built-in topics follow the app language, and topics
/// made by people keep the [name] they were given.
String hubTopicName(BuildContext context, Object? key, Object? name) =>
    screenMessages[UiTranslations.localeOf(context)]?['topic.$key'] ??
    name.toString();
