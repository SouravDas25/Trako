import 'package:flutter/material.dart';

class DeleteDialog {
  /// Asks before [deleteCallback] runs. With a [confirmWord], the user must type
  /// that word first.
  static Future<void> show(
      {required BuildContext context,
      required String title,
      required String message,
      required VoidCallback deleteCallback,
      String? confirmWord}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteDialogContent(
          title: title, message: message, confirmWord: confirmWord),
    );
    if (confirmed == true) deleteCallback();
  }
}

class _DeleteDialogContent extends StatefulWidget {
  final String title;
  final String message;
  final String? confirmWord;

  const _DeleteDialogContent(
      {required this.title, required this.message, this.confirmWord});

  @override
  State<_DeleteDialogContent> createState() => _DeleteDialogContentState();
}

class _DeleteDialogContentState extends State<_DeleteDialogContent> {
  late bool _canConfirm = widget.confirmWord == null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          if (widget.confirmWord != null) ...[
            const SizedBox(height: 16),
            TextField(
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Type ${widget.confirmWord} to confirm',
                border: const OutlineInputBorder(),
              ),
              onChanged: (text) => setState(
                  () => _canConfirm = text.trim() == widget.confirmWord),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text("No"),
        ),
        TextButton(
          onPressed: _canConfirm ? () => Navigator.pop(context, true) : null,
          child: const Text("Yes"),
        ),
      ],
    );
  }
}
