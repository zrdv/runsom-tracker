import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import '../widgets/connection_error_dialog.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({required this.controller, super.key});
  final AppController controller;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  late final TextEditingController _server;
  late final TextEditingController _token;
  bool _obscure = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(
      text: widget.controller.data.settings.serverUrl,
    );
    _token = TextEditingController(
      text: widget.controller.data.settings.apiToken,
    );
  }

  @override
  void dispose() {
    _server.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (!_canConnect || _saving) return;
    setState(() => _saving = true);
    final result = await widget.controller.saveConnection(
      _server.text,
      _token.text,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!result.isSuccess) {
      await showConnectionErrorDialog(context, result);
    }
  }

  bool get _canConnect =>
      _server.text.trim().isNotEmpty && _token.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 56),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: acid,
                        borderRadius: BorderRadius.circular(23),
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        size: 36,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  Text(
                    'Вход в собственную\nтюрьму.',
                    style: Theme.of(context).textTheme.displayLarge,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Подключите Runsom Tracker к своему серверу. До подтверждения токена функции трекера закрыты.',
                    style: TextStyle(
                      color: Color(0xFF667179),
                      fontSize: 16,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 34),
                  TextField(
                    controller: _server,
                    enabled: !_saving,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Адрес сервера',
                      hintText: 'https://runsom.terminalka.org',
                      prefixIcon: Icon(Icons.dns_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _token,
                    enabled: !_saving,
                    onChanged: (_) => setState(() {}),
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'API-токен',
                      prefixIcon: const Icon(Icons.key_rounded),
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: _canConnect && !_saving ? _connect : null,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.link_rounded),
                    label: Text(_saving ? 'Проверяем…' : 'Подключение'),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Токен шифруется ключом Android Keystore и не попадает в логи.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF7B858B)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
