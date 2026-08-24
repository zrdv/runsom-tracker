import 'package:flutter/material.dart';

import '../services/native_bridge.dart';

Future<void> showConnectionErrorDialog(
  BuildContext context,
  ConnectionCheckResult result,
) {
  final (title, message, icon) = switch (result.status) {
    ConnectionCheckStatus.invalidAddress => (
      'Неверный адрес',
      'Укажите полный HTTPS-адрес сервера, например '
          'https://runsom.terminalka.org.',
      Icons.link_off_rounded,
    ),
    ConnectionCheckStatus.unauthorized => (
      'Неверный токен',
      'Runsom отклонил API-токен. Проверьте, что он скопирован полностью и без лишних символов.',
      Icons.key_off_rounded,
    ),
    ConnectionCheckStatus.incompatible => (
      'Сервер не подходит',
      'Несовместимая версия Runsom или неправильный адрес сервера.',
      Icons.sync_problem_rounded,
    ),
    ConnectionCheckStatus.unavailable => (
      'Не удалось проверить соединение',
      'Сервер временно недоступен или телефон не смог выйти в интернет. Это не означает, что токен неправильный.',
      Icons.cloud_off_rounded,
    ),
    ConnectionCheckStatus.serverError => (
      'Неожиданный ответ сервера',
      result.httpStatus == null
          ? 'Runsom не смог проверить подключение.'
          : 'Runsom ответил HTTP ${result.httpStatus}. Подключение не сохранено.',
      Icons.error_outline_rounded,
    ),
    ConnectionCheckStatus.success => (
      'Подключено',
      'Авторизация подтверждена.',
      Icons.check_circle_outline_rounded,
    ),
  };

  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(icon),
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          if (result.technicalMessage case final technical?) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F2EF),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                technical,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: Color(0xFF59646A),
                ),
              ),
            ),
          ],
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Ок'),
        ),
      ],
    ),
  );
}
