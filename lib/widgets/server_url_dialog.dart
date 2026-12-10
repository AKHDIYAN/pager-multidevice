import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';

/// Dialog pengaturan URL backend yang bisa dibuka SEBELUM login.
/// Memakai penyimpanan yang sama dengan menu Settings (`saved_api_base_url`).
/// Mengembalikan URL yang disimpan, atau null bila dibatalkan.
Future<String?> showServerUrlDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const ServerUrlDialog(),
  );
}

class ServerUrlDialog extends StatefulWidget {
  const ServerUrlDialog({super.key});

  @override
  State<ServerUrlDialog> createState() => _ServerUrlDialogState();
}

class _ServerUrlDialogState extends State<ServerUrlDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;
  String? _statusText;
  bool? _statusOk;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: StorageService.getBaseUrl());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// Validasi sama dengan dialog URL di SettingsScreen.
  String? _validatedUrl() {
    final normalized = StorageService.normalizeBaseUrl(_ctrl.text);
    final uri = Uri.tryParse(normalized);
    if (normalized.isEmpty ||
        uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      setState(() => _errorText = 'Masukkan URL valid (contoh: https://pager.aksivastudio.id)');
      return null;
    }
    setState(() => _errorText = null);
    return normalized;
  }

  Future<void> _testConnection() async {
    final url = _validatedUrl();
    if (url == null) return;
    setState(() {
      _isBusy = true;
      _statusText = 'Menghubungi server...';
      _statusOk = null;
    });
    final ok = await AuthService.checkServer(url);
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _statusOk = ok;
      _statusText = ok ? 'Server terhubung ✓' : 'Server tidak dapat dihubungi';
    });
  }

  Future<void> _save() async {
    final url = _validatedUrl();
    if (url == null) return;
    setState(() => _isBusy = true);
    await StorageService.saveBaseUrl(url);
    if (!mounted) return;
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('URL Server / Backend API'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _ctrl,
            enabled: !_isBusy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: 'https://pager.aksivastudio.id',
              helperText: 'Isi domain root backend (tanpa / di akhir)',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _isBusy ? null : _save(),
          ),
          if (_statusText != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  _statusOk == null
                      ? Icons.sync
                      : (_statusOk! ? Icons.check_circle : Icons.error_outline),
                  size: 18,
                  color: _statusOk == null
                      ? AppTheme.textMuted
                      : (_statusOk! ? AppTheme.successGreen : AppTheme.dangerRed),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _statusText!,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isBusy ? null : _testConnection,
          child: const Text('Tes Koneksi'),
        ),
        TextButton(
          onPressed: _isBusy ? null : () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: _isBusy ? null : _save,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
