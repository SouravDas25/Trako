import 'package:flutter/material.dart';
import 'package:tracko/Utils/HealthCheckUtil.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/services/api_client.dart';

/// Changes the address of the server. Takes a new one only if it answers.
class BackendUrlDialog extends StatefulWidget {
  /// Called once the address has changed.
  final VoidCallback onChanged;

  const BackendUrlDialog({super.key, required this.onChanged});

  @override
  State<BackendUrlDialog> createState() => _BackendUrlDialogState();
}

class _BackendUrlDialogState extends State<BackendUrlDialog> {
  final _controller = TextEditingController(text: ApiConfig.baseUrl);
  bool _isChecking = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    await ApiConfig.reset();
    _finish('Backend URL reset to default');
  }

  Future<void> _save() async {
    var url = _controller.text.trim();
    if (url.isEmpty) return;
    if (url.endsWith('/')) url = url.substring(0, url.length - 1);

    setState(() => _isChecking = true);
    if (await HealthCheckUtil.checkHealth(url)) {
      await ApiConfig.setBaseUrl(url);
      _finish('Backend URL updated');
      return;
    }
    if (!mounted) return;
    setState(() => _isChecking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Connection failed or invalid response'),
        backgroundColor: Colors.red,
      ),
    );
  }

  /// Lets the app use the new address, and closes the dialog.
  void _finish(String message) {
    sl<ApiClient>().updateBaseUrl(ApiConfig.baseUrl);
    widget.onChanged();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text("Update Backend URL"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            enabled: !_isChecking,
            decoration: const InputDecoration(
              labelText: "Backend URL",
              hintText: "http://192.168.1.100:8080",
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            "Restart app might be required for changes to take full effect.",
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          if (_isChecking) ...const [
            SizedBox(height: 16),
            CircularProgressIndicator(),
            SizedBox(height: 8),
            Text("Verifying connection..."),
          ],
        ],
      ),
      actions: _isChecking
          ? const []
          : [
              TextButton(
                onPressed: _reset,
                style: TextButton.styleFrom(foregroundColor: Colors.orange),
                child: const Text("Reset Default"),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
              TextButton(onPressed: _save, child: const Text("Save")),
            ],
    );
  }
}
