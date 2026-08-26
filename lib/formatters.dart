import 'package:flutter/material.dart';

import 'models/activity_history.dart';
import 'models/workout.dart';
import 'theme.dart';

const _months = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];
const _monthsTitle = [
  'Январь',
  'Февраль',
  'Март',
  'Апрель',
  'Май',
  'Июнь',
  'Июль',
  'Август',
  'Сентябрь',
  'Октябрь',
  'Ноябрь',
  'Декабрь',
];
const _weekdays = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];

String two(int value) => value.toString().padLeft(2, '0');

String formatDuration(int seconds, {bool compact = false}) {
  final safe = seconds.clamp(0, 9999999);
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final secs = safe % 60;
  if (compact) {
    if (hours > 0) return '$hours ч ${two(minutes)} мин';
    return '$minutes мин';
  }
  return '${two(hours)}:${two(minutes)}:${two(secs)}';
}

String formatMoney(int cents) {
  final rubles = cents ~/ 100;
  final raw = rubles.toString();
  final parts = <String>[];
  for (var end = raw.length; end > 0; end -= 3) {
    parts.add(raw.substring((end - 3).clamp(0, raw.length), end));
  }
  return '${parts.reversed.join(' ')} ₽';
}

String formatDate(DateTime date) {
  final local = date.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}

String formatDay(DateTime date) {
  final local = date.toLocal();
  return '${_weekdays[local.weekday - 1]}, ${local.day} ${_months[local.month - 1]}';
}

String formatMonth(DateTime date) {
  final local = date.toLocal();
  return '${_monthsTitle[local.month - 1]} ${local.year}';
}

String formatMonthName(DateTime date) => _monthsTitle[date.toLocal().month - 1];

String formatHistoryDateTime(DateTime date) {
  final local = date.toLocal();
  return '${local.day} ${_months[local.month - 1]} · ${formatTime(local)}';
}

String formatPayout(int kopecks) => '+${formatMoney(kopecks)}';

String formatWalletBalance(int kopecks) {
  final safe = kopecks.clamp(0, 999999999999);
  if (safe == 0) return '0 руб.';
  if (safe < 100) return '$safe коп.';
  final rubles = safe ~/ 100;
  final raw = rubles.toString();
  final parts = <String>[];
  for (var end = raw.length; end > 0; end -= 3) {
    parts.add(raw.substring((end - 3).clamp(0, raw.length), end));
  }
  return '${parts.reversed.join(' ')} руб.';
}

String formatTime(DateTime date) {
  final local = date.toLocal();
  return '${two(local.hour)}:${two(local.minute)}';
}

String formatDateTime(DateTime date, {required bool showDate}) =>
    showDate ? '${formatDate(date)}, ${formatTime(date)}' : formatTime(date);

String activityStatusTitle(Workout workout) {
  if (workout.deliveryStatus == DeliveryStatus.failedPermanently) {
    return 'Не удалось отправить';
  }
  if (workout.serverStatus == ServerActivityStatus.rejected) {
    return switch (workout.decision) {
      'insufficient_duration' => 'Недостаточно продолжительная активность',
      'no_steps' => 'Шаги не обнаружены',
      _ => 'Тренировка отклонена',
    };
  }
  if (workout.payoutStatus == PayoutStatus.succeeded) {
    return 'Выплата получена';
  }
  if (workout.payoutStatus == PayoutStatus.notPaid) {
    return 'Принята без выплаты';
  }
  if (workout.serverStatus == ServerActivityStatus.accepted) {
    return 'Тренировка принята';
  }
  return switch (workout.deliveryStatus) {
    DeliveryStatus.pending => 'Ожидает отправки',
    DeliveryStatus.sending => 'Отправляется',
    DeliveryStatus.delivered || DeliveryStatus.syncing => 'Сервер проверяет',
    DeliveryStatus.complete => 'Обработка завершена',
    DeliveryStatus.failedPermanently => 'Не удалось отправить',
  };
}

String? activityStatusMessage(Workout workout) {
  if (workout.lastDeliveryError == 'unauthorized') {
    return 'Сервер не принял токен. Проверьте подключение в настройках.';
  }
  if (workout.lastDeliveryError != null &&
      workout.deliveryStatus != DeliveryStatus.complete) {
    return switch (workout.lastDeliveryError) {
      'invalid_request' =>
        'Backend отклонил тело активности. Ниже сохранён точный ответ сервера.',
      'unsupported_schema_version' =>
        'Backend не поддерживает эту версию формата активности.',
      'dns_error' => 'Телефон не смог найти сервер через DNS.',
      'timeout' => 'Сервер не ответил до истечения таймаута.',
      'tls_error' => 'Телефон не смог установить защищённое TLS-соединение.',
      _ =>
        'Связаться с сервером пока не удалось. Активность сохранена и не потеряется.',
    };
  }
  if (workout.serverStatus == ServerActivityStatus.rejected) {
    return switch (workout.decision) {
      'insufficient_duration' =>
        'Активное время оказалось меньше требования сервера.',
      'no_steps' => 'Сервер получил активность без зафиксированных шагов.',
      _ => 'Сервер отклонил активность.',
    };
  }
  if (workout.payoutStatus == PayoutStatus.notPaid) {
    return switch (workout.payoutFailureReason) {
      'insufficient_funds' =>
        'Условия выполнены, но в кошельке Runsom недостаточно средств.',
      'provider_refused' =>
        'Условия выполнены, но платёжный провайдер отказал в переводе.',
      _ => 'Условия выполнены, но выплата окончательно не состоялась.',
    };
  }
  if (workout.payoutStatus == PayoutStatus.succeeded) {
    return 'Деньги зачислены. Надзиратель претензий не имеет.';
  }
  return null;
}

String activityDiagnosticText(Workout workout) {
  final lines = <String>[
    'Activity ID: ${workout.id}',
    if (workout.lastDeliveryAttemptAt != null)
      'Попытка: ${workout.lastDeliveryAttemptAt!.toLocal().toIso8601String()}',
    if (workout.lastRequestMethod != null || workout.lastRequestUrl != null)
      'Запрос: ${workout.lastRequestMethod ?? '?'} ${workout.lastRequestUrl ?? '?'}',
    'HTTP: ${workout.lastHttpStatus?.toString() ?? 'ответ не получен'}',
    'Код: ${workout.lastDeliveryError ?? '—'}',
    if (workout.lastErrorMessage != null)
      'Сообщение: ${workout.lastErrorMessage}',
  ];
  return lines.join('\n');
}

Color activityStatusColor(Workout workout) {
  if (workout.serverStatus == ServerActivityStatus.rejected ||
      workout.deliveryStatus == DeliveryStatus.failedPermanently ||
      workout.payoutStatus == PayoutStatus.notPaid) {
    return orange;
  }
  if (workout.payoutStatus == PayoutStatus.succeeded) {
    return const Color(0xFF328A37);
  }
  return const Color(0xFF68747C);
}

String historyOutcomeTitle(ActivityOutcome outcome) => switch (outcome) {
  ActivityOutcome.processing => 'В обработке',
  ActivityOutcome.paid => 'Оплачено',
  ActivityOutcome.notPaid => 'Без выплаты',
  ActivityOutcome.rejected => 'Отклонено',
};

String historyOutcomeMessage(ActivityOutcome outcome) => switch (outcome) {
  ActivityOutcome.processing => 'Активность или выплата ещё обрабатывается.',
  ActivityOutcome.paid => 'Выплата успешно выполнена.',
  ActivityOutcome.notPaid =>
    'Активность принята, но выплата окончательно не состоялась.',
  ActivityOutcome.rejected => 'Сервер проверил и отклонил активность.',
};

String? historyReasonText(ActivityOutcome outcome, String? reasonCode) {
  if (outcome == ActivityOutcome.rejected) {
    return switch (reasonCode) {
      'insufficient_duration' => 'Полезная длительность меньше 90 минут',
      'no_steps' => 'Во время активности не зафиксированы шаги',
      _ => 'Сервер не указал причину отклонения',
    };
  }
  if (outcome == ActivityOutcome.notPaid) {
    return switch (reasonCode) {
      'insufficient_funds' =>
        'В StorageWallet недостаточно денег; повторной выплаты не будет',
      'provider_refused' =>
        'ЮMoney отклонил перевод; повторной выплаты не будет',
      _ => 'Сервер не указал причину отсутствия выплаты',
    };
  }
  return null;
}

Color historyOutcomeColor(ActivityOutcome outcome) => switch (outcome) {
  ActivityOutcome.processing => const Color(0xFF68747C),
  ActivityOutcome.paid => const Color(0xFF328A37),
  ActivityOutcome.notPaid || ActivityOutcome.rejected => orange,
};

Color historyOutcomeSurface(ActivityOutcome outcome) => switch (outcome) {
  ActivityOutcome.processing => const Color(0xFFE8EBE8),
  ActivityOutcome.paid => const Color(0xFFE2F3D9),
  ActivityOutcome.notPaid ||
  ActivityOutcome.rejected => const Color(0xFFFFE7D4),
};
