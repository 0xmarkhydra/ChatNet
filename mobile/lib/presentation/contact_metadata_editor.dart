import 'package:flutter/material.dart';

import '../localization.dart';

/// Contact metadata form shared by the Contacts profile and conversation details.
Future<String?> showContactMetadataEditor(
  BuildContext context, {
  required String field,
  required String initialValue,
}) {
  final nickname = field == 'nickname';
  var draft = initialValue;
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        tr(context, nickname ? 'friend.nicknameTitle' : 'friend.note'),
      ),
      content: TextFormField(
        key: ValueKey('contact-edit-$field'),
        initialValue: draft,
        onChanged: (value) => draft = value,
        maxLength: nickname ? 60 : 1500,
        decoration: InputDecoration(
          labelText: tr(
            context,
            nickname ? 'friend.nicknameLabel' : 'friend.noteLabel',
          ),
          hintText: nickname ? tr(context, 'friend.nicknameHint') : null,
        ),
        minLines: 1,
        maxLines: nickname ? 1 : 5,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tr(context, 'common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, draft.trim()),
          child: Text(tr(context, 'friend.save')),
        ),
      ],
    ),
  );
}
