// DO NOT EDIT. This is code generated via package:intl/generate_localized.dart
// This is a library that provides messages for a ru locale. All the
// messages from the main program should be duplicated here with the same
// function name.

// Ignore issues from commonly used lints in this file.
// ignore_for_file:unnecessary_brace_in_string_interps, unnecessary_new
// ignore_for_file:prefer_single_quotes,comment_references, directives_ordering
// ignore_for_file:annotate_overrides,prefer_generic_function_type_aliases
// ignore_for_file:unused_import, file_names, avoid_escaping_inner_quotes
// ignore_for_file:unnecessary_string_interpolations, unnecessary_string_escapes

import 'package:intl/intl.dart';
import 'package:intl/message_lookup_by_library.dart';

final messages = new MessageLookup();

typedef String MessageIfAbsent(String messageStr, List<dynamic> args);

class MessageLookup extends MessageLookupByLibrary {
  String get localeName => 'ru';

  static String m0(name) => "Добавлено: ${name}";

  static String m1(name) => "Очистить статистику IP/доменов для «${name}»?";

  static String m2(value) => "Скопировано: ${value}";

  static String m3(name) => "Статистика IP/доменов для «${name}» очищена";

  static String m4(previous) =>
      "Прежняя группа ${previous} недоступна, автоопределение не удалось; правила прокси приостановлены";

  static String m5(previous, next) =>
      "Прежняя группа ${previous} недоступна; автоматически выбрана ${next}";

  static String m6(count) =>
      "Сбросить все настроенные правила (${count}) на этой платформе к значению по умолчанию? Список процессов и статистика трафика сохранятся.";

  static String m7(count) =>
      "Сброшено правил к значению по умолчанию: ${count}";

  static String m8(count) => "Обнаружено раз: ${count}";

  static String m9(days) => "Каждые ${days} дн.";

  static String m10(count, skipped) =>
      "Будет добавлено: ${count}, пропущено (уже есть): ${skipped}";

  static String m11(detail) => "Не удалось очистить данные: ${detail}";

  static String m12(homeDir) =>
      "Каталог данных приложения (${homeDir}) отсутствует или является символической ссылкой/точкой соединения, поэтому concord не может безопасно инициализироваться.";

  static String m13(path, homeDir) =>
      "concord не может обратиться к файлу ${path}, так как он находится вне каталога данных приложения (${homeDir}).";

  static String m14(path) =>
      "concord отказал в доступе к ${path}. Проверьте отсутствие символических ссылок, точек соединения и жёстких ссылок в каталоге данных или заново авторизуйте службу Helper.";

  static String m15(path) =>
      "concord отклонил переход по символической ссылке или точке соединения: ${path}.";

  static String m16(code) =>
      "Windows отказалась запускать FlClashCore.exe (ошибка ${code}). Политики контроля приложений, такие как Smart App Control или AppLocker, блокируют неподписанные программы; разрешите FlClash в этой политике или отключите её и повторите попытку.";

  static String m17(name) =>
      "Приложение два раза подряд не смогло завершить запуск. Чтобы разорвать цикл, профиль ${name} снят с выбора, а автоматическая настройка пропущена. Вы можете выбрать его снова в любой момент.";

  static String m18(url) => "Создать профиль по ссылке ${url}?";

  static String m19(message) =>
      "Ядро не может разобрать этот прокси: ${message}";

  static String m20(proxy, target) =>
      "${proxy} подключается через ${target}, а ${target} снова ведёт к ${proxy}, поэтому подключение зацикливается";

  static String m21(name) =>
      "Имя ${name} уже занято другим прокси или группой прокси";

  static String m22(path) =>
      "Группы прокси ссылаются друг на друга по кругу: ${path}";

  static String m23(name) =>
      "Резервом для пустой группы может быть только прокси, а ${name} не существует или является группой прокси";

  static String m24(name, message) =>
      "${name}: недопустимое регулярное выражение: ${message}";

  static String m25(name) => "Прокси для подключения ${name} не существует";

  static String m26(names) => "Эти провайдеры прокси не существуют: ${names}";

  static String m27(names) => "Эти прокси или политики не существуют: ${names}";

  static String m28(name) =>
      "${name} — встроенное имя политики, его нельзя использовать";

  static String m29(count) =>
      "Проблем: ${count}, применение профиля может завершиться ошибкой";

  static String m30(count) =>
      "${Intl.plural(count, one: '${count} день назад', few: '${count} дня назад', many: '${count} дней назад', other: '${count} дня назад')}";

  static String m31(count) => "${count} дн. назад";

  static String m32(label) =>
      "Вы уверены, что хотите удалить выбранные элементы (${label})?";

  static String m33(label) => "Вы уверены, что хотите удалить «${label}»?";

  static String m34(label) => "Сведения: ${label}";

  static String m35(name) =>
      "Подключение через ${name} ведёт обратно к прокси, который его использует, поэтому соединение остановлено";

  static String m36(label) => "Поле «${label}» не может быть пустым";

  static String m37(label) => "«${label}» уже существует";

  static String m38(count) => "Ошибок: ${count}";

  static String m39(label, message) => "${label}: ${message}";

  static String m40(name) => "${name}: уже последняя версия";

  static String m41(name) => "${name}: обновлено";

  static String m42(action) =>
      "Уже используется для «${action}». При сохранении будет перенесено сюда.";

  static String m43(modifiers) =>
      "Добавьте хотя бы одну из клавиш: ${modifiers}";

  static String m44(count) =>
      "${Intl.plural(count, one: '${count} час назад', few: '${count} часа назад', many: '${count} часов назад', other: '${count} часа назад')}";

  static String m45(count) => "${count} ч назад";

  static String m46(count) =>
      "${Intl.plural(count, one: '${count} час', few: '${count} часа', many: '${count} часов', other: '${count} часа')}";

  static String m47(target) => "${target} — недопустимая политика";

  static String m48(proxyName) => "${proxyName} — недопустимый прокси";

  static String m49(providerName) =>
      "${providerName} — недопустимый провайдер прокси";

  static String m50(ruleSet) => "${ruleSet} — недопустимый набор правил";

  static String m51(subRule) => "${subRule} — недопустимый SUB_RULE";

  static String m52(score) =>
      "По прямым наблюдениям трафика этого IP оценка риска составляет ${score}.";

  static String m53(score, isp) =>
      "Прямых данных по этому IP нет; используется общая оценка ${score} сети ${isp}.";

  static String m54(count) =>
      "${Intl.plural(count, one: '${count} элемент', few: '${count} элемента', many: '${count} элементов', other: '${count} элемента')}";

  static String m55(line, message) => "Строка ${line}: ${message}";

  static String m56(appName) =>
      "1. Откройте Системные настройки > Конфиденциальность и безопасность\n2. Выберите Службы геолокации\n3. Найдите и отметьте ${appName} в списке\n\nПосле настройки вернитесь в приложение и продолжайте работу. Спасибо за сотрудничество.";

  static String m57(label, max) => "«${label}» — не более ${max} символов";

  static String m58(size) => "Освобождено ${size}";

  static String m59(count) =>
      "${Intl.plural(count, one: '${count} минуту назад', few: '${count} минуты назад', many: '${count} минут назад', other: '${count} минуты назад')}";

  static String m60(count) => "${count} мин назад";

  static String m61(count) =>
      "${Intl.plural(count, one: '${count} месяц назад', few: '${count} месяца назад', many: '${count} месяцев назад', other: '${count} месяца назад')}";

  static String m62(count) => "${count} мес. назад";

  static String m63(code) =>
      "Сервер запретил доступ (HTTP ${code}). Возможно, ссылка устарела или учётные данные неверны";

  static String m64(code) => "Сервер отклонил запрос (HTTP ${code})";

  static String m65(code) =>
      "По этому адресу ничего не найдено (HTTP ${code}). Проверьте правильность URL";

  static String m66(detail) => "Сетевой запрос не выполнен: ${detail}";

  static String m67(code) =>
      "На сервере произошла ошибка (HTTP ${code}). Повторите попытку позже";

  static String m68(label) => "Пока нет: ${label}";

  static String m69(label, min, max) =>
      "Значение «${label}» должно быть от ${min} до ${max}";

  static String m70(label) => "Значение «${label}» должно быть числом";

  static String m71(profile) =>
      "Переопределение исходящих для ${profile} сброшено и перезагружено";

  static String m72(max) => "Введите целое число от 0 до ${max}";

  static String m73(profile, modified, matched) =>
      "Применено к ${profile} (изменено ${modified} / совпало ${matched})";

  static String m74(label) =>
      "Значение «${label}» должно быть от 1024 до 49151";

  static String m75(count, matched) =>
      "Задано: ${count} · совпадений: ${matched}";

  static String m76(protocol) =>
      "Удалить правило изменения параметров для ${protocol}? После удаления выполнится горячая перезагрузка и восстановятся исходные значения профиля.";

  static String m77(max) => "Превышено допустимое значение (макс. ${max})";

  static String m78(value) =>
      "Целое; пусто или 0 — не задавать (ядро: ${value})";

  static String m79(value) => "мс; пусто или 0 — не задавать (ядро: ${value})";

  static String m80(value) => "МиБ; пусто или 0 — не задавать (ядро: ${value})";

  static String m81(bytes) => "→ ${bytes} B";

  static String m82(mbps) => "→ ${mbps} Mbps";

  static String m83(rounded, mbps) =>
      "Округлено до ${rounded} МБ/с → ${mbps} Mbps";

  static String m84(count) => "${count} правил(а) протоколов";

  static String m85(modified, matched) =>
      "Обновлено узлов: ${modified} / ${matched}, конфигурация перезагружена";

  static String m86(profile, modified, matched) =>
      "${profile}: обновлено узлов ${modified} / ${matched}, конфигурация перезагружена";

  static String m87(matched) =>
      "Правило сохранено (совпадений: ${matched}, файл не изменён)";

  static String m88(profile, matched) =>
      "${profile}: правило сохранено (совпадений: ${matched}, файл не изменён) и перезагружено";

  static String m89(profile, modified, matched) =>
      "${profile}: обновлено узлов ${modified} / ${matched}, связанные профили обновлены";

  static String m90(profile) =>
      "Ошибка перезагрузки: файл и правило ${profile} откачены";

  static String m91(count) => "+${count} внешних ожидают загрузки";

  static String m92(label, profiles) =>
      "«${label}» всё ещё используется профилями: ${profiles}. После удаления они будут работать неправильно. Вы уверены, что хотите удалить его?";

  static String m93(count, label) =>
      "${Intl.plural(count, other: '${label} прокси')}";

  static String m94(name, count) => "${name} и другие (${count} прокси)";

  static String m95(removed) =>
      "Будут удалены прокси: ${removed}. Строка с изменённым именем считается новым прокси, а пользовательские профили, ссылающиеся на удалённые, пометят их как отсутствующие. Применить?";

  static String m96(removed, added) =>
      "Будут удалены прокси: ${removed}. Будут добавлены: ${added}. Строка с изменённым именем считается новым прокси, а пользовательские профили, ссылающиеся на удалённые, пометят их как отсутствующие. Применить?";

  static String m97(count) =>
      "Также применить к ${count} существующим цепочкам этого профиля";

  static String m98(names) => "Удалены цепочки без доступных узлов: ${names}.";

  static String m99(max) =>
      "Число комбинаций многоэтапной цепочки не должно превышать ${max}. Уменьшите число узлов на этапах.";

  static String m100(name, detail) =>
      "${name} (производное имя конфликтует с ${detail})";

  static String m101(name) => "${name} (дубликат имени цепочки)";

  static String m102(name, detail) =>
      "${name} (дубликат узла после обрезки пробелов: ${detail})";

  static String m103(name) =>
      "${name} (зарезервированное имя или внутренний префикс)";

  static String m104(name) => "${name} (конфликт с существующей группой)";

  static String m105(name) => "${name} (конфликт с существующим узлом)";

  static String m106(count) => "Цепочек: ${count}";

  static String m107(name) =>
      "Удалить цепочку «${name}» и очистить её упоминания?";

  static String m108(count) =>
      "Будет создано около ${count} производных узлов; это замедлит цикл проверки.";

  static String m109(hops) => "Этапов: ${hops}";

  static String m110(current, max) => "${current}/${max} эт.";

  static String m111(max) => "Цепочка поддерживает не более ${max} этапов.";

  static String m112(details) =>
      "Обнаружены конфликты имён цепочек прокси: ${details}.";

  static String m113(details) => "Удалены отсутствующие узлы: ${details}.";

  static String m114(field) =>
      "${field}: требуется неотрицательное целое число";

  static String m115(index) => "Транзитный этап ${index}";

  static String m116(count, names) =>
      "${count} добавленных правил всё ещё ссылаются на удалённые цепочки (${names}).";

  static String m117(error) =>
      "Ошибка выполнения скрипта; автоочистка цепочек пропущена: ${error}";

  static String m118(count) => "Выбрано: ${count}";

  static String m119(count) =>
      "Подписка вернула только ${count} узлов без пересечения с текущими цепочками; автоочистка пропущена.";

  static String m120(label) =>
      "На «${label}» всё ещё ссылаются правила, группы прокси, прокси для подключения, DNS или NTP этого профиля, и после удаления эти ссылки перестанут работать. Вы уверены, что хотите удалить её?";

  static String m121(count, label) =>
      "${Intl.plural(count, one: '${label} правило', few: '${label} правила', many: '${label} правил', other: '${label} правила')}";

  static String m122(appName) => "${appName} (Безопасный режим)";

  static String m123(count) =>
      "${Intl.plural(count, one: '${count} секунда', few: '${count} секунды', many: '${count} секунд', other: '${count} секунды')}";

  static String m124(count) => "Действуют: ${count}";

  static String m125(count) => "Выбрано: ${count}";

  static String m126(time) => "Проверено в ${time}";

  static String m127(count) =>
      "${Intl.plural(count, one: '${count} настройка', few: '${count} настройки', many: '${count} настроек', other: '${count} настройки')}";

  static String m128(link) => "Не удалось прочитать прокси из ${link}";

  static String m129(label) => "«${label}» — только одно значение";

  static String m130(current, target) =>
      "Переключиться с ${current} на ${target}? Текущие VPN/прокси-соединения будут разорваны, и приложение перезапустится для полного освобождения ресурсов старого ядра.";

  static String m131(current, target) =>
      "Переключиться с ${current} на ${target}? Текущие прокси-соединения будут разорваны, старый процесс ядра будет полностью остановлен, после чего запустится новое ядро.";

  static String m132(error) => "Не удалось переключить ядро: ${error}";

  static String m133(target) => "Переключено на ${target}";

  static String m134(label) => "Значение «${label}» должно быть URL";

  static String m135(count) =>
      "${Intl.plural(count, one: '${count} год назад', few: '${count} года назад', many: '${count} лет назад', other: '${count} года назад')}";

  static String m136(count) =>
      "${Intl.plural(count, one: '${count} г. назад', few: '${count} г. назад', many: '${count} л. назад', other: '${count} г. назад')}";

  final messages = _notInlinedMessages(_notInlinedMessages);
  static Map<String, Function> _notInlinedMessages(_) => <String, Function>{
    "about": MessageLookupByLibrary.simpleMessage("О программе"),
    "accessControl": MessageLookupByLibrary.simpleMessage("Контроль доступа"),
    "accessControlAddExecutable": MessageLookupByLibrary.simpleMessage(
      "Добавить исполняемый файл",
    ),
    "accessControlAddProcessName": MessageLookupByLibrary.simpleMessage(
      "Добавить имя процесса",
    ),
    "accessControlAddedProcess": m0,
    "accessControlAllowDesc": MessageLookupByLibrary.simpleMessage(
      "Через VPN проходят только выбранные приложения",
    ),
    "accessControlAndroidVpnHint": MessageLookupByLibrary.simpleMessage(
      "Определение приложений Android работает только в режиме VPN",
    ),
    "accessControlClearEndpointStats": MessageLookupByLibrary.simpleMessage(
      "Очистить статистику IP/доменов",
    ),
    "accessControlClearEndpointStatsConfirm": MessageLookupByLibrary.simpleMessage(
      "Очистить статистику IP/доменов всех процессов и приложений? Статистика трафика и правила контроля доступа не изменятся.",
    ),
    "accessControlClearHistory": MessageLookupByLibrary.simpleMessage(
      "Очистить ненастроенную историю",
    ),
    "accessControlClearTrafficStats": MessageLookupByLibrary.simpleMessage(
      "Очистить статистику трафика",
    ),
    "accessControlClearTrafficStatsConfirm": MessageLookupByLibrary.simpleMessage(
      "Очистить статистику трафика всех процессов и приложений? Правила контроля доступа не изменятся.",
    ),
    "accessControlDesc": MessageLookupByLibrary.simpleMessage(
      "Выбор приложений, использующих прокси",
    ),
    "accessControlDisabledAndPausedDesc": MessageLookupByLibrary.simpleMessage(
      "Контроль доступа приложений выключен (приостановлен; возобновите вручную после включения)",
    ),
    "accessControlDisabledDesc": MessageLookupByLibrary.simpleMessage(
      "Контроль доступа приложений отключён",
    ),
    "accessControlDisplayFilter": MessageLookupByLibrary.simpleMessage(
      "Фильтр отображения",
    ),
    "accessControlEmptyAndroid": MessageLookupByLibrary.simpleMessage(
      "Подходящие приложения не найдены",
    ),
    "accessControlEmptyAndroidFindProcess": MessageLookupByLibrary.simpleMessage(
      "Пока нет захваченных приложений. Включите VPN и поиск процесса и направьте трафик через это приложение.",
    ),
    "accessControlEmptyDesktop": MessageLookupByLibrary.simpleMessage(
      "Процессы ещё не обнаружены. Включите поиск процессов или добавьте исполняемый файл вручную.",
    ),
    "accessControlEndpointStatsCleared": MessageLookupByLibrary.simpleMessage(
      "Статистика IP/доменов очищена",
    ),
    "accessControlEndpointsClearData": MessageLookupByLibrary.simpleMessage(
      "Очистить данные",
    ),
    "accessControlEndpointsClearDataConfirm": m1,
    "accessControlEndpointsCopied": m2,
    "accessControlEndpointsCopy": MessageLookupByLibrary.simpleMessage(
      "Копировать",
    ),
    "accessControlEndpointsDataCleared": m3,
    "accessControlEndpointsDomainColumn": MessageLookupByLibrary.simpleMessage(
      "Домены",
    ),
    "accessControlEndpointsEmpty": MessageLookupByLibrary.simpleMessage(
      "Нет записей",
    ),
    "accessControlEndpointsIpColumn": MessageLookupByLibrary.simpleMessage(
      "IP",
    ),
    "accessControlEndpointsLimitBoth": MessageLookupByLibrary.simpleMessage(
      "Достигнуты лимиты IP и доменов (по 65535). Самые редкие и старые записи удаляются автоматически.",
    ),
    "accessControlEndpointsLimitDomain": MessageLookupByLibrary.simpleMessage(
      "Достигнут лимит доменов (65535). Самые редкие и старые записи удаляются автоматически.",
    ),
    "accessControlEndpointsLimitIp": MessageLookupByLibrary.simpleMessage(
      "Достигнут лимит IP (65535). Самые редкие и старые записи удаляются автоматически.",
    ),
    "accessControlEndpointsNextPage": MessageLookupByLibrary.simpleMessage(
      "Следующая страница",
    ),
    "accessControlEndpointsPageInputHint": MessageLookupByLibrary.simpleMessage(
      "Стр.",
    ),
    "accessControlEndpointsPrevPage": MessageLookupByLibrary.simpleMessage(
      "Предыдущая страница",
    ),
    "accessControlEndpointsSort": MessageLookupByLibrary.simpleMessage(
      "Сортировка",
    ),
    "accessControlEndpointsSortCountAsc": MessageLookupByLibrary.simpleMessage(
      "По подключениям (возрастание)",
    ),
    "accessControlEndpointsSortCountDesc": MessageLookupByLibrary.simpleMessage(
      "По подключениям (убывание)",
    ),
    "accessControlEndpointsSortNameAsc": MessageLookupByLibrary.simpleMessage(
      "По имени (A-Z)",
    ),
    "accessControlEndpointsSortNameDesc": MessageLookupByLibrary.simpleMessage(
      "По имени (Z-A)",
    ),
    "accessControlEndpointsSortRecentAsc": MessageLookupByLibrary.simpleMessage(
      "Сначала старые",
    ),
    "accessControlEndpointsSortRecentDesc":
        MessageLookupByLibrary.simpleMessage("Сначала недавние"),
    "accessControlFallbackAuto": MessageLookupByLibrary.simpleMessage(
      "Автоопределение",
    ),
    "accessControlFallbackAutoTag": MessageLookupByLibrary.simpleMessage(
      "Определено автоматически из текущего профиля",
    ),
    "accessControlFallbackGroup": MessageLookupByLibrary.simpleMessage(
      "Прокси-группа",
    ),
    "accessControlFallbackManual": MessageLookupByLibrary.simpleMessage(
      "Задано вручную для этого профиля",
    ),
    "accessControlFallbackMissing": MessageLookupByLibrary.simpleMessage(
      "Доступная прокси-группа не найдена; правила прокси приостановлены, выберите группу вручную",
    ),
    "accessControlFallbackMissingWithPrevious": m4,
    "accessControlFallbackReplaced": m5,
    "accessControlFilterNonInternetApps": MessageLookupByLibrary.simpleMessage(
      "Скрыть приложения без доступа в сеть",
    ),
    "accessControlFilterSystemApps": MessageLookupByLibrary.simpleMessage(
      "Скрыть системные приложения",
    ),
    "accessControlFilterTotalTraffic": MessageLookupByLibrary.simpleMessage(
      "Общий трафик (по умолчанию)",
    ),
    "accessControlKeepPrivateDirect": MessageLookupByLibrary.simpleMessage(
      "Оставлять LAN напрямую в режиме прокси",
    ),
    "accessControlLegacyVpnBypass": MessageLookupByLibrary.simpleMessage(
      "Дополнительно: обход VPN",
    ),
    "accessControlManualEntry": MessageLookupByLibrary.simpleMessage(
      "Добавлено вручную",
    ),
    "accessControlMatchName": MessageLookupByLibrary.simpleMessage("Имя"),
    "accessControlMatchPath": MessageLookupByLibrary.simpleMessage("Путь"),
    "accessControlNotAllowDesc": MessageLookupByLibrary.simpleMessage(
      "Выбранные приложения исключаются из VPN",
    ),
    "accessControlPause": MessageLookupByLibrary.simpleMessage("Пауза"),
    "accessControlPausedDesc": MessageLookupByLibrary.simpleMessage(
      "Контроль доступа приложений приостановлен",
    ),
    "accessControlReject": MessageLookupByLibrary.simpleMessage("Отклонить"),
    "accessControlRequiresFindProcess": MessageLookupByLibrary.simpleMessage(
      "Поиск процессов отключён; правила и сбор процессов не работают",
    ),
    "accessControlRequiresRuleMode": MessageLookupByLibrary.simpleMessage(
      "Правила контроля доступа действуют только в режиме правил",
    ),
    "accessControlResetRules": MessageLookupByLibrary.simpleMessage(
      "Сбросить правила",
    ),
    "accessControlResetRulesConfirm": m6,
    "accessControlResume": MessageLookupByLibrary.simpleMessage("Возобновить"),
    "accessControlRuleSavedInactive": MessageLookupByLibrary.simpleMessage(
      "Правило сохранено, но контроль доступа сейчас неактивен",
    ),
    "accessControlRulesReset": m7,
    "accessControlSeenCount": m8,
    "accessControlSelect": MessageLookupByLibrary.simpleMessage("Выбрать"),
    "accessControlSettings": MessageLookupByLibrary.simpleMessage(
      "Настройки контроля доступа",
    ),
    "accessControlSource": MessageLookupByLibrary.simpleMessage(
      "Источник списка",
    ),
    "accessControlSourceAppList": MessageLookupByLibrary.simpleMessage(
      "Список приложений",
    ),
    "accessControlSourceFindProcess": MessageLookupByLibrary.simpleMessage(
      "Поиск процесса",
    ),
    "accessControlTrafficResetCustom": MessageLookupByLibrary.simpleMessage(
      "Своё число дней",
    ),
    "accessControlTrafficResetCycle": MessageLookupByLibrary.simpleMessage(
      "Цикл сброса трафика",
    ),
    "accessControlTrafficResetDays": m9,
    "accessControlTrafficResetDaysLabel": MessageLookupByLibrary.simpleMessage(
      "Дни",
    ),
    "accessControlTrafficResetInvalidDays":
        MessageLookupByLibrary.simpleMessage(
          "Введите целое число от 1 до 3650",
        ),
    "accessControlTrafficResetNever": MessageLookupByLibrary.simpleMessage(
      "Не сбрасывать",
    ),
    "accessControlTrafficStatsCleared": MessageLookupByLibrary.simpleMessage(
      "Статистика трафика очищена",
    ),
    "account": MessageLookupByLibrary.simpleMessage("Аккаунт"),
    "action": MessageLookupByLibrary.simpleMessage("Действие"),
    "actionDelayTest": MessageLookupByLibrary.simpleMessage(
      "Проверить все задержки",
    ),
    "actionDirectMode": MessageLookupByLibrary.simpleMessage("Прямой режим"),
    "actionGlobalMode": MessageLookupByLibrary.simpleMessage(
      "Глобальный режим",
    ),
    "actionMode": MessageLookupByLibrary.simpleMessage("Переключить режим"),
    "actionProxy": MessageLookupByLibrary.simpleMessage("Системный прокси"),
    "actionRuleMode": MessageLookupByLibrary.simpleMessage("Режим правил"),
    "actionStart": MessageLookupByLibrary.simpleMessage("Старт/Стоп"),
    "actionTun": MessageLookupByLibrary.simpleMessage("TUN"),
    "actionUpdateProfiles": MessageLookupByLibrary.simpleMessage(
      "Обновить профили",
    ),
    "actionView": MessageLookupByLibrary.simpleMessage("Показать/Скрыть"),
    "add": MessageLookupByLibrary.simpleMessage("Добавить"),
    "addCustomProxy": MessageLookupByLibrary.simpleMessage("Добавить прокси"),
    "addFilters": MessageLookupByLibrary.simpleMessage("Добавить фильтры"),
    "addNodes": MessageLookupByLibrary.simpleMessage("Добавить узлы"),
    "addOverrideEntry": MessageLookupByLibrary.simpleMessage(
      "Добавить параметр",
    ),
    "addProfile": MessageLookupByLibrary.simpleMessage("Добавить профиль"),
    "addProxyGroup": MessageLookupByLibrary.simpleMessage(
      "Добавить группу прокси",
    ),
    "addProxyProviders": MessageLookupByLibrary.simpleMessage(
      "Добавить провайдеров прокси",
    ),
    "addRule": MessageLookupByLibrary.simpleMessage("Добавить правило"),
    "addSettingEntry": MessageLookupByLibrary.simpleMessage(
      "Добавить параметр",
    ),
    "addSsid": MessageLookupByLibrary.simpleMessage("Добавить SSID"),
    "addSubLink": MessageLookupByLibrary.simpleMessage(
      "Добавить дополнительную ссылку",
    ),
    "addSubProfile": MessageLookupByLibrary.simpleMessage(
      "Добавить дополнительный профиль",
    ),
    "addWidget": MessageLookupByLibrary.simpleMessage("Добавить виджет"),
    "addedRules": MessageLookupByLibrary.simpleMessage("Добавленные правила"),
    "additionalParameters": MessageLookupByLibrary.simpleMessage(
      "Дополнительные параметры",
    ),
    "additionalPrefix": MessageLookupByLibrary.simpleMessage("Префикс имени"),
    "additionalSuffix": MessageLookupByLibrary.simpleMessage("Суффикс имени"),
    "address": MessageLookupByLibrary.simpleMessage("Адрес"),
    "addressHelp": MessageLookupByLibrary.simpleMessage("Адрес сервера WebDAV"),
    "addressTip": MessageLookupByLibrary.simpleMessage(
      "Введите корректный адрес WebDAV",
    ),
    "advancedConfig": MessageLookupByLibrary.simpleMessage(
      "Расширенная конфигурация",
    ),
    "advancedConfigDesc": MessageLookupByLibrary.simpleMessage(
      "Сеть, DNS, добавленные правила и скрипты",
    ),
    "ageEncryptedProfile": MessageLookupByLibrary.simpleMessage(
      "Зашифрованный профиль",
    ),
    "ageSecretKey": MessageLookupByLibrary.simpleMessage("Секретный ключ age"),
    "ageSecretKeyRequiredTip": MessageLookupByLibrary.simpleMessage(
      "Профиль зашифрован с помощью age, для расшифровки нужен секретный ключ age",
    ),
    "agree": MessageLookupByLibrary.simpleMessage("Согласен"),
    "allowBypass": MessageLookupByLibrary.simpleMessage(
      "Разрешить приложениям обходить VPN",
    ),
    "allowLan": MessageLookupByLibrary.simpleMessage("Разрешить LAN"),
    "allowedIps": MessageLookupByLibrary.simpleMessage("Разрешённые IP"),
    "app": MessageLookupByLibrary.simpleMessage("Приложение"),
    "appAccessControl": MessageLookupByLibrary.simpleMessage(
      "Контроль доступа приложений",
    ),
    "appIconDesign": MessageLookupByLibrary.simpleMessage(
      "Дизайн значка приложения",
    ),
    "appProxiesEmpty": MessageLookupByLibrary.simpleMessage(
      "Нет локальных прокси",
    ),
    "appendSystemDns": MessageLookupByLibrary.simpleMessage(
      "Добавлять системный DNS",
    ),
    "authentication": MessageLookupByLibrary.simpleMessage("Аутентификация"),
    "authenticationDesc": MessageLookupByLibrary.simpleMessage(
      "Аутентификация требует логин и пароль для локального порта прокси.",
    ),
    "authenticationSystemProxyDesc": MessageLookupByLibrary.simpleMessage(
      "Пока включена аутентификация, системный прокси не применяется.",
    ),
    "authorize": MessageLookupByLibrary.simpleMessage("Разрешить"),
    "authorized": MessageLookupByLibrary.simpleMessage("Разрешено"),
    "auto": MessageLookupByLibrary.simpleMessage("Авто"),
    "autoCheckUpdate": MessageLookupByLibrary.simpleMessage(
      "Автопроверка обновлений",
    ),
    "autoCloseConnections": MessageLookupByLibrary.simpleMessage(
      "Автозакрытие соединений",
    ),
    "autoCloseConnectionsDesc": MessageLookupByLibrary.simpleMessage(
      "Автозакрытие соединений обрывает открытые соединения при смене прокси.",
    ),
    "autoLaunch": MessageLookupByLibrary.simpleMessage("Автозапуск"),
    "autoPollInterval": MessageLookupByLibrary.simpleMessage(
      "Интервал автоопроса",
    ),
    "autoPollIntervalInvalid": MessageLookupByLibrary.simpleMessage(
      "Введите целое число от 30 до 2592000",
    ),
    "autoRoute": MessageLookupByLibrary.simpleMessage(
      "Автоматическая маршрутизация",
    ),
    "autoRun": MessageLookupByLibrary.simpleMessage("Автовключение"),
    "autoRunDesc": MessageLookupByLibrary.simpleMessage(
      "Автовключение запускает прокси при открытии приложения.",
    ),
    "autoSetSystemDns": MessageLookupByLibrary.simpleMessage(
      "Автонастройка системного DNS",
    ),
    "autoUpdate": MessageLookupByLibrary.simpleMessage("Автообновление"),
    "autoUpdateInterval": MessageLookupByLibrary.simpleMessage(
      "Интервал автообновления (минуты)",
    ),
    "back": MessageLookupByLibrary.simpleMessage("Назад"),
    "backup": MessageLookupByLibrary.simpleMessage("Резервное копирование"),
    "backupAndRestore": MessageLookupByLibrary.simpleMessage(
      "Резервное копирование и восстановление",
    ),
    "backupAndRestoreDesc": MessageLookupByLibrary.simpleMessage(
      "Синхронизация данных через WebDAV или файлы",
    ),
    "backupFromNewerVersion": MessageLookupByLibrary.simpleMessage(
      "Резервная копия создана более новой версией приложения. Обновите приложение перед восстановлением",
    ),
    "backupSuccess": MessageLookupByLibrary.simpleMessage(
      "Резервная копия создана",
    ),
    "basicInfo": MessageLookupByLibrary.simpleMessage("Основная информация"),
    "basicStrategy": MessageLookupByLibrary.simpleMessage("Базовые политики"),
    "batchAdd": MessageLookupByLibrary.simpleMessage("Массовое добавление"),
    "batchImport": MessageLookupByLibrary.simpleMessage("Массовый импорт"),
    "batchLinkInputTip": MessageLookupByLibrary.simpleMessage(
      "По одной ссылке на строку",
    ),
    "batchListInputTip": MessageLookupByLibrary.simpleMessage(
      "По одному значению на строку или через запятую",
    ),
    "batchMapInputTip": MessageLookupByLibrary.simpleMessage(
      "По одной записи на строку: ключ, пробел, значение",
    ),
    "batchPreviewTip": m10,
    "batchUrlInputTip": MessageLookupByLibrary.simpleMessage(
      "По одному URL на строку",
    ),
    "batteryOptimizationDesc": MessageLookupByLibrary.simpleMessage(
      "Игнорирование оптимизации батареи позволяет приложению работать в фоне.",
    ),
    "bind": MessageLookupByLibrary.simpleMessage("Привязать"),
    "blacklistMode": MessageLookupByLibrary.simpleMessage(
      "Режим чёрного списка",
    ),
    "blockConnection": MessageLookupByLibrary.simpleMessage(
      "Заблокировать соединение",
    ),
    "bypassDomain": MessageLookupByLibrary.simpleMessage("Исключённые домены"),
    "bypassDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Исключённые домены действуют только при включённом системном прокси.",
    ),
    "bypassPrivateRoute": MessageLookupByLibrary.simpleMessage(
      "Обходить частные адреса",
    ),
    "bypassPrivateRouteDesc": MessageLookupByLibrary.simpleMessage(
      "При обходе частных адресов адреса LAN, loopback и multicast идут в обход TUN.",
    ),
    "cache": MessageLookupByLibrary.simpleMessage("Кэш"),
    "cacheAlgorithm": MessageLookupByLibrary.simpleMessage("Алгоритм кэша"),
    "cacheCorrupt": MessageLookupByLibrary.simpleMessage(
      "Кэш повреждён. Очистить его?",
    ),
    "cacheMaxSize": MessageLookupByLibrary.simpleMessage("Размер кэша"),
    "cameraPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "Разрешите доступ к камере в системных настройках, чтобы сканировать QR-коды, или выберите изображение QR-кода из галереи.",
    ),
    "cameraPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "Требуется доступ к камере",
    ),
    "cameraUnavailable": MessageLookupByLibrary.simpleMessage(
      "Камера недоступна",
    ),
    "cancel": MessageLookupByLibrary.simpleMessage("Отмена"),
    "cancelSelectAll": MessageLookupByLibrary.simpleMessage("Снять выделение"),
    "cannotSave": MessageLookupByLibrary.simpleMessage("Не удалось сохранить"),
    "changeProxyFailedTip": MessageLookupByLibrary.simpleMessage(
      "Не удалось переключить прокси; восстановлен предыдущий выбор",
    ),
    "changelogBreaking": MessageLookupByLibrary.simpleMessage(
      "Важные изменения",
    ),
    "changelogFeatures": MessageLookupByLibrary.simpleMessage("Новые функции"),
    "changelogFixes": MessageLookupByLibrary.simpleMessage("Исправления"),
    "changelogPerformance": MessageLookupByLibrary.simpleMessage(
      "Производительность",
    ),
    "changelogReverts": MessageLookupByLibrary.simpleMessage("Откаты"),
    "checkCertificate": MessageLookupByLibrary.simpleMessage(
      "Проверять TLS-сертификаты",
    ),
    "checkCertificateDesc": MessageLookupByLibrary.simpleMessage(
      "Без проверки TLS-сертификатов подписки и резервные копии уязвимы для атаки «человек посередине».",
    ),
    "checkUpdate": MessageLookupByLibrary.simpleMessage("Проверить обновления"),
    "checkUpdateError": MessageLookupByLibrary.simpleMessage(
      "У вас уже последняя версия",
    ),
    "cipher": MessageLookupByLibrary.simpleMessage("Шифр"),
    "clearData": MessageLookupByLibrary.simpleMessage("Очистить данные"),
    "clearDataAndExitTip": MessageLookupByLibrary.simpleMessage(
      "Все профили, настройки и локальные данные будут удалены, после чего приложение закроется. Откройте его снова, чтобы начать заново.",
    ),
    "clearDataFailed": m11,
    "clearSearch": MessageLookupByLibrary.simpleMessage("Очистить поиск"),
    "clientFingerprint": MessageLookupByLibrary.simpleMessage(
      "Отпечаток клиента",
    ),
    "clipboardExport": MessageLookupByLibrary.simpleMessage(
      "Экспорт в буфер обмена",
    ),
    "clipboardImport": MessageLookupByLibrary.simpleMessage(
      "Импорт из буфера обмена",
    ),
    "clipboardWriteFailed": MessageLookupByLibrary.simpleMessage(
      "Не удалось скопировать в буфер обмена. Возможно, выделение слишком велико",
    ),
    "close": MessageLookupByLibrary.simpleMessage("Закрыть"),
    "closeConnections": MessageLookupByLibrary.simpleMessage(
      "Закрыть соединения",
    ),
    "color": MessageLookupByLibrary.simpleMessage("Цвет"),
    "colorSchemes": MessageLookupByLibrary.simpleMessage("Цветовые схемы"),
    "columns": MessageLookupByLibrary.simpleMessage("Столбцы"),
    "compatible": MessageLookupByLibrary.simpleMessage("Режим совместимости"),
    "concordCongestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "concord использует встроенный стек Rust TCP/IP (поддерживаются cubic, reno и bbr; bbr3 откатывается к cubic).",
    ),
    "concordPathHomeUnavailableTip": m12,
    "concordPathOutsideHomeTip": m13,
    "concordPathPermissionDeniedTip": m14,
    "concordPathSymlinkTip": m15,
    "concordTunNotice": MessageLookupByLibrary.simpleMessage(
      "concord использует встроенный нативный стек Rust, поэтому выбор стека скрыт. Перехват DNS и параметры маршрутизации остаются активными.",
    ),
    "confirm": MessageLookupByLibrary.simpleMessage("Подтвердить"),
    "confirmClearAllData": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите удалить все данные?",
    ),
    "confirmDeleteProxyGroup": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите удалить эту группу прокси?",
    ),
    "confirmExitWindow": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите закрыть текущее окно?",
    ),
    "confirmForceCrashCore": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите принудительно завершить ядро со сбоем?",
    ),
    "congestionControl": MessageLookupByLibrary.simpleMessage(
      "Управление перегрузкой",
    ),
    "congestionController": MessageLookupByLibrary.simpleMessage(
      "Управление перегрузкой TCP",
    ),
    "congestionControllerDesc": MessageLookupByLibrary.simpleMessage(
      "Управление перегрузкой TCP действует только при использовании стека mips.",
    ),
    "connected": MessageLookupByLibrary.simpleMessage("Подключено"),
    "connecting": MessageLookupByLibrary.simpleMessage("Подключение…"),
    "connection": MessageLookupByLibrary.simpleMessage("Соединение"),
    "connections": MessageLookupByLibrary.simpleMessage("Соединения"),
    "connectivity": MessageLookupByLibrary.simpleMessage("Подключение: "),
    "content": MessageLookupByLibrary.simpleMessage("Содержимое"),
    "contentNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Содержимое не может быть пустым",
    ),
    "contentScheme": MessageLookupByLibrary.simpleMessage("Контентная"),
    "controlGlobalAddedRules": MessageLookupByLibrary.simpleMessage(
      "Управление глобальными добавленными правилами",
    ),
    "copy": MessageLookupByLibrary.simpleMessage("Копировать"),
    "copyEnvVar": MessageLookupByLibrary.simpleMessage(
      "Копировать переменные окружения",
    ),
    "copyLink": MessageLookupByLibrary.simpleMessage("Копировать ссылку"),
    "copySuccess": MessageLookupByLibrary.simpleMessage("Скопировано"),
    "core": MessageLookupByLibrary.simpleMessage("Ядро"),
    "coreBlockedByPolicyTip": m16,
    "coreBlockedBySmartAppControlTip": MessageLookupByLibrary.simpleMessage(
      "Smart App Control в Windows заблокировал неподписанный FlClashCore.exe. Откройте Безопасность Windows → Управление приложениями и браузером → Параметры Smart App Control, выберите «Выкл.» и снова запустите FlClash. Повторно включить Smart App Control без переустановки Windows нельзя.",
    ),
    "coreStatus": MessageLookupByLibrary.simpleMessage("Статус ядра"),
    "country": MessageLookupByLibrary.simpleMessage("Регион"),
    "countryOrRegion": MessageLookupByLibrary.simpleMessage("Страна / регион"),
    "crashDetected": MessageLookupByLibrary.simpleMessage("Обнаружен сбой"),
    "crashDetectedTip": m17,
    "crashTest": MessageLookupByLibrary.simpleMessage("Тест сбоя"),
    "create": MessageLookupByLibrary.simpleMessage("Создать"),
    "createProfileFromUrlTip": m18,
    "creationTime": MessageLookupByLibrary.simpleMessage("Время создания"),
    "custom": MessageLookupByLibrary.simpleMessage("Вручную"),
    "customIssueCoreRejected": m19,
    "customIssueDialerLoop": m20,
    "customIssueDuplicateName": m21,
    "customIssueEmptyName": MessageLookupByLibrary.simpleMessage(
      "Имя не задано",
    ),
    "customIssueGroupLoop": m22,
    "customIssueInvalidEmptyFallback": m23,
    "customIssueInvalidFilter": m24,
    "customIssueMissingDialer": m25,
    "customIssueMissingProviders": m26,
    "customIssueMissingProxies": m27,
    "customIssueNoProxySource": MessageLookupByLibrary.simpleMessage(
      "Не выбраны ни прокси, ни провайдеры прокси, поэтому ядро отклонит эту группу",
    ),
    "customIssueReservedName": m28,
    "customIssuesSummary": m29,
    "customProfile": MessageLookupByLibrary.simpleMessage("Пользовательский"),
    "customProfileDesc": MessageLookupByLibrary.simpleMessage(
      "Группы прокси и правила из прокси приложения и других профилей",
    ),
    "customProfileResources": MessageLookupByLibrary.simpleMessage(
      "Ресурсы пользовательских профилей",
    ),
    "customProfileResourcesDesc": MessageLookupByLibrary.simpleMessage(
      "Прокси, провайдеры правил, фильтры и наборы значков",
    ),
    "customUrl": MessageLookupByLibrary.simpleMessage("Свой URL"),
    "cut": MessageLookupByLibrary.simpleMessage("Вырезать"),
    "dark": MessageLookupByLibrary.simpleMessage("Тёмная"),
    "dashboard": MessageLookupByLibrary.simpleMessage("Панель"),
    "databaseWriteFailedTip": MessageLookupByLibrary.simpleMessage(
      "Не удалось сохранить изменение; оно отменено",
    ),
    "daysAgo": m30,
    "daysAgoShort": m31,
    "defaultSelected": MessageLookupByLibrary.simpleMessage(
      "Выбор по умолчанию",
    ),
    "defaultText": MessageLookupByLibrary.simpleMessage("По умолчанию"),
    "definitionNotMap": MessageLookupByLibrary.simpleMessage(
      "Конфигурация должна быть YAML-словарём с полями name и type",
    ),
    "delay": MessageLookupByLibrary.simpleMessage("Задержка"),
    "delayFailed": MessageLookupByLibrary.simpleMessage("Сбой"),
    "delayTest": MessageLookupByLibrary.simpleMessage("Тест задержки"),
    "delayTestButtonCompactDesc": MessageLookupByLibrary.simpleMessage(
      "При включении показывается только значок теста задержки, при отключении — значок и текст.",
    ),
    "delete": MessageLookupByLibrary.simpleMessage("Удалить"),
    "deleteMultipTip": m32,
    "deleteTip": m33,
    "desc": MessageLookupByLibrary.simpleMessage(
      "Многоплатформенный прокси-клиент на основе ClashMeta: простой и удобный, с открытым исходным кодом и без рекламы.",
    ),
    "destination": MessageLookupByLibrary.simpleMessage("Назначение"),
    "destinationGeoIP": MessageLookupByLibrary.simpleMessage(
      "GeoIP назначения",
    ),
    "destinationIPASN": MessageLookupByLibrary.simpleMessage(
      "ASN IP назначения",
    ),
    "details": m34,
    "detectionTip": MessageLookupByLibrary.simpleMessage(
      "Использует сторонний API; только для справки",
    ),
    "developerMode": MessageLookupByLibrary.simpleMessage("Режим разработчика"),
    "developerModeEnableTip": MessageLookupByLibrary.simpleMessage(
      "Режим разработчика включён.",
    ),
    "dialerProxy": MessageLookupByLibrary.simpleMessage(
      "Прокси для подключения",
    ),
    "dialerProxyDesc": MessageLookupByLibrary.simpleMessage(
      "Прокси для подключения — исход, через который идёт обращение к NTP-серверу.",
    ),
    "dialerProxyLoopStopped": m35,
    "direct": MessageLookupByLibrary.simpleMessage("Прямой"),
    "directIpVersion": MessageLookupByLibrary.simpleMessage("Прямой трафик"),
    "directIpVersionDesc": MessageLookupByLibrary.simpleMessage(
      "Добавляет отдельный исходящий DIRECT с выбранной версией IP для правил и групп без изменения исходного профиля (автоматически применяется при ручном и автообновлении). Не затрагивает глобальный режим direct, адреса прокси-серверов и запросы к вышестоящим DNS; «только v4» / «только v6» блокирует прямые соединения по другому стеку.",
    ),
    "directIpVersionIpv4Only": MessageLookupByLibrary.simpleMessage(
      "только v4",
    ),
    "directIpVersionIpv4Prefer": MessageLookupByLibrary.simpleMessage(
      "v4 приорит.",
    ),
    "directIpVersionIpv6OffOnlyV6Hint": MessageLookupByLibrary.simpleMessage(
      "Внимание: верхнеуровневый IPv6 выключен, поэтому «только v6» сломает разрешение прямых доменов.",
    ),
    "directIpVersionIpv6OffPreferV6Hint": MessageLookupByLibrary.simpleMessage(
      "Подсказка: верхнеуровневый IPv6 выключен, поэтому «v6 приорит.» сразу переходит на IPv4.",
    ),
    "directIpVersionIpv6Only": MessageLookupByLibrary.simpleMessage(
      "только v6",
    ),
    "directIpVersionIpv6Prefer": MessageLookupByLibrary.simpleMessage(
      "v6 приорит.",
    ),
    "directIpVersionShort": MessageLookupByLibrary.simpleMessage("Прямой"),
    "disableIcmpForwarding": MessageLookupByLibrary.simpleMessage(
      "Отключить пересылку ICMP",
    ),
    "disableIcmpForwardingDesc": MessageLookupByLibrary.simpleMessage(
      "При отключённой пересылке ICMP TUN сам отвечает на ping, поэтому ping больше не показывает реальную задержку.",
    ),
    "disableKeepAlive": MessageLookupByLibrary.simpleMessage(
      "Отключить TCP keep-alive",
    ),
    "disableUDP": MessageLookupByLibrary.simpleMessage("Отключить UDP"),
    "disabled": MessageLookupByLibrary.simpleMessage("Выключено"),
    "discardChanges": MessageLookupByLibrary.simpleMessage(
      "Отменить изменения?",
    ),
    "disclaimer": MessageLookupByLibrary.simpleMessage(
      "Отказ от ответственности",
    ),
    "disclaimerAcceptContent": MessageLookupByLibrary.simpleMessage(
      "Устанавливая, копируя или используя Программу, вы подтверждаете, что прочитали и приняли это заявление полностью. Если вы не согласны с каким-либо его условием, немедленно прекратите использование и удалите Программу.",
    ),
    "disclaimerAcceptTitle": MessageLookupByLibrary.simpleMessage(
      "Принятие условий",
    ),
    "disclaimerChangesContent": MessageLookupByLibrary.simpleMessage(
      "Разработчики могут изменять это заявление в любом выпуске; изменения вступают в силу с момента публикации выпуска. Продолжая пользоваться Программой после обновления, вы принимаете изменённое заявление.",
    ),
    "disclaimerChangesTitle": MessageLookupByLibrary.simpleMessage(
      "Изменения заявления",
    ),
    "disclaimerDesc": MessageLookupByLibrary.simpleMessage(
      "Перед использованием FlClash (далее — «Программа») внимательно прочитайте это заявление и убедитесь, что понимаете его полностью. Нажимая «Согласен», вы подтверждаете, что прочитали, поняли и принимаете все приведённые ниже условия. Если вы не согласны, нажмите «Выход» и прекратите использование Программы.",
    ),
    "disclaimerLiabilityContent": MessageLookupByLibrary.simpleMessage(
      "В максимальной степени, допустимой применимым законодательством, ни разработчики, ни участники проекта не несут ответственности за любой прямой, косвенный, случайный, особый, штрафной или последующий ущерб, возникший в результате использования или невозможности использования Программы, включая, помимо прочего, потерю данных, повреждение устройства, сбои сети, прерывание деятельности, упущенную выгоду или связанные с этим правовые споры, даже если они были предупреждены о возможности такого ущерба.",
    ),
    "disclaimerLiabilityTitle": MessageLookupByLibrary.simpleMessage(
      "Ограничение ответственности",
    ),
    "disclaimerLicenseContent": MessageLookupByLibrary.simpleMessage(
      "Программа распространяется с открытым исходным кодом по лицензии GPL-3.0. Вы можете свободно использовать, изменять и распространять её при соблюдении этой лицензии: производные работы также должны распространяться по GPL-3.0 с сохранением уведомлений об авторских правах.\n\nСторонние компоненты Программы, включая ядро Clash.Meta, распространяются по своим собственным лицензиям. Авторы оригинала не несут ответственности за проблемы, возникшие в изменённых или распространяемых третьими лицами версиях.",
    ),
    "disclaimerLicenseTitle": MessageLookupByLibrary.simpleMessage(
      "Лицензия с открытым исходным кодом",
    ),
    "disclaimerNoServiceStatement": MessageLookupByLibrary.simpleMessage(
      "Сама Программа не предоставляет прокси-серверы, узлы, подписки или услуги доступа к сети и не состоит в партнёрских, агентских или гарантийных отношениях с поставщиками таких услуг.",
    ),
    "disclaimerPrivacyContent": MessageLookupByLibrary.simpleMessage(
      "Программа не собирает и не отправляет адреса ваших подписок, сведения об узлах, содержимое конфигураций, посещённые сайты, записи о подключениях, содержимое трафика и журналы. Эти данные хранятся только на вашем устройстве, и у разработчиков нет к ним доступа.\n\nПрограмма обращается к сети только при использовании соответствующих функций, например загружает указанный вами адрес подписки при обновлении профиля или обращается к GitHub при проверке обновлений.\n\nНи одна версия (Android, Windows, macOS, Linux) не содержит никаких сервисов статистики или отчётов о сбоях.",
    ),
    "disclaimerPrivacyTitle": MessageLookupByLibrary.simpleMessage(
      "Сбор данных и конфиденциальность",
    ),
    "disclaimerReadToEnd": MessageLookupByLibrary.simpleMessage(
      "Дочитайте до конца",
    ),
    "disclaimerResponsibilityContent": MessageLookupByLibrary.simpleMessage(
      "Вы самостоятельно убеждаетесь, что использование Программы законно в вашей стране или регионе, и единолично несёте юридическую ответственность за все действия с ней и их последствия.\n\nПодписки, узлы и конфигурации, которые вы импортируете, выбираете вы сами. Законность их источника, безопасность содержимого и надёжность сервиса — вопрос между вами и их поставщиками.",
    ),
    "disclaimerResponsibilityTitle": MessageLookupByLibrary.simpleMessage(
      "Ваша ответственность",
    ),
    "disclaimerRestateHint": MessageLookupByLibrary.simpleMessage(
      "Введите заявление выше",
    ),
    "disclaimerRestateMismatch": MessageLookupByLibrary.simpleMessage(
      "Не совпадает с текстом заявления",
    ),
    "disclaimerRestateTip": MessageLookupByLibrary.simpleMessage(
      "Чтобы подтвердить, что вы ознакомились с ним, полностью введите следующее заявление в поле ниже:",
    ),
    "disclaimerRestateTitle": MessageLookupByLibrary.simpleMessage(
      "Повторите заявление",
    ),
    "disclaimerSoftwareContent": MessageLookupByLibrary.simpleMessage(
      "Программа — это клиент сетевого прокси с открытым исходным кодом на основе ядра Clash.Meta (mihomo). Она предоставляет только локальные инструменты: управление конфигурациями, маршрутизацию по правилам и пересылку трафика.",
    ),
    "disclaimerSoftwareTitle": MessageLookupByLibrary.simpleMessage(
      "Характер программы",
    ),
    "disclaimerThirdPartyContent": MessageLookupByLibrary.simpleMessage(
      "Ссылки на подписки, файлы конфигурации, наборы правил, скрипты, внешние ресурсы и внешние ссылки предоставляются третьими лицами. Разработчики не могут проверять и не проверяют их законность, точность, безопасность и доступность и не дают на них никаких гарантий.\n\nУтечка данных, финансовые потери, блокировка аккаунта или иной ущерб, вызванные сторонним контентом, урегулируются между вами и третьим лицом; разработчики не несут за это никакой ответственности.",
    ),
    "disclaimerThirdPartyTitle": MessageLookupByLibrary.simpleMessage(
      "Сторонний контент",
    ),
    "disclaimerUsageContent": MessageLookupByLibrary.simpleMessage(
      "Программа предназначена только для некоммерческого использования: обучения, обмена опытом и технических исследований. Любое коммерческое использование строго запрещено, включая, помимо прочего, платное распространение, продажу в комплекте, использование в составе коммерческого сервиса или ведение деятельности от имени Программы. Любая коммерческая деятельность не имеет отношения к Программе и её разработчикам.\n\nСтрого запрещено использовать Программу для действий, нарушающих законы вашей страны или региона, включая, помимо прочего, обход законно установленных ограничений доступа к сети, распространение незаконной информации, сетевые атаки и нарушение законных прав других лиц.",
    ),
    "disclaimerUsageTitle": MessageLookupByLibrary.simpleMessage(
      "Ограничения использования",
    ),
    "disclaimerWarrantyContent": MessageLookupByLibrary.simpleMessage(
      "Программа предоставляется «как есть» и «по мере доступности», без каких-либо явных или подразумеваемых гарантий, включая, помимо прочего, гарантии товарной пригодности, пригодности для определённой цели, ненарушения прав, бесперебойной работы, отсутствия ошибок и уязвимостей.\n\nРазработчики не гарантируют, что Программа будет соответствовать вашим потребностям или работать без сбоев и ошибок.",
    ),
    "disclaimerWarrantyTitle": MessageLookupByLibrary.simpleMessage(
      "Отсутствие гарантий",
    ),
    "disconnected": MessageLookupByLibrary.simpleMessage("Отключено"),
    "discoverNewVersion": MessageLookupByLibrary.simpleMessage(
      "Доступна новая версия",
    ),
    "dnsHijacking": MessageLookupByLibrary.simpleMessage("Перехват DNS"),
    "dnsHijackingDesc": MessageLookupByLibrary.simpleMessage(
      "Отключение прекращает перехват только запросов на порт 53 к внешним IP; виртуальный DNS TUN по-прежнему обрабатывается ядром.",
    ),
    "dnsIpv6Desc": MessageLookupByLibrary.simpleMessage(
      "Управляет только тем, возвращает ли входящий DNS записи AAAA / Fake-IP v6; не останавливает внутреннее двухстековое разрешение IPv6 для доменов при исходящем подключении DIRECT.",
    ),
    "dnsMode": MessageLookupByLibrary.simpleMessage("Режим DNS"),
    "dnsOverrideDesc": MessageLookupByLibrary.simpleMessage(
      "Добавленные здесь параметры заменяют DNS всех профилей из URL и файлов; остальные остаются такими, как в профиле. DNS пользовательского профиля задаётся в его содержимом.",
    ),
    "docked": MessageLookupByLibrary.simpleMessage("Закреплённая"),
    "domain": MessageLookupByLibrary.simpleMessage("Домен"),
    "download": MessageLookupByLibrary.simpleMessage("Загрузка"),
    "downloadBandwidth": MessageLookupByLibrary.simpleMessage(
      "Скорость загрузки",
    ),
    "edit": MessageLookupByLibrary.simpleMessage("Редактировать"),
    "editDashboardHint": MessageLookupByLibrary.simpleMessage(
      "Нажмите на карточку для смены размера, перетащите для сортировки",
    ),
    "editGlobalRules": MessageLookupByLibrary.simpleMessage(
      "Редактировать глобальные правила",
    ),
    "editProxy": MessageLookupByLibrary.simpleMessage("Редактировать прокси"),
    "editProxyGroup": MessageLookupByLibrary.simpleMessage(
      "Редактировать группу прокси",
    ),
    "editRule": MessageLookupByLibrary.simpleMessage("Редактировать правило"),
    "editSsid": MessageLookupByLibrary.simpleMessage("Изменить SSID"),
    "editorUnavailable": MessageLookupByLibrary.simpleMessage(
      "Редактор недоступен",
    ),
    "emptyFallback": MessageLookupByLibrary.simpleMessage(
      "Резерв для пустой группы",
    ),
    "emptyTip": m36,
    "en": MessageLookupByLibrary.simpleMessage("Английский"),
    "enabled": MessageLookupByLibrary.simpleMessage("Включено"),
    "entries": MessageLookupByLibrary.simpleMessage(" записей"),
    "error": MessageLookupByLibrary.simpleMessage("Ошибка"),
    "errorDetails": MessageLookupByLibrary.simpleMessage("Подробности ошибки"),
    "exclude": MessageLookupByLibrary.simpleMessage("Скрыть из недавних задач"),
    "excludeFilter": MessageLookupByLibrary.simpleMessage("Фильтр исключения"),
    "excludeInterface": MessageLookupByLibrary.simpleMessage(
      "Исключённые интерфейсы",
    ),
    "excludeInterfaceDesc": MessageLookupByLibrary.simpleMessage(
      "Исключённые интерфейсы действуют только в Linux: трафик с них, например с docker0, идёт в обход TUN.",
    ),
    "excludeSsids": MessageLookupByLibrary.simpleMessage("Исключённые SSID"),
    "excludeSsidsDesc": MessageLookupByLibrary.simpleMessage(
      "При подключении к Wi-Fi с исключённым SSID состояние работы приложения переключается автоматически.",
    ),
    "existsTip": m37,
    "exit": MessageLookupByLibrary.simpleMessage("Выход"),
    "exitFullScreen": MessageLookupByLibrary.simpleMessage(
      "Выйти из полноэкранного режима",
    ),
    "exitNodes": MessageLookupByLibrary.simpleMessage("Выходные узлы"),
    "expand": MessageLookupByLibrary.simpleMessage("Стандартный"),
    "expectedStatus": MessageLookupByLibrary.simpleMessage("Ожидаемый статус"),
    "expireTime": MessageLookupByLibrary.simpleMessage("Срок действия"),
    "exportFile": MessageLookupByLibrary.simpleMessage("Экспорт файла"),
    "exportLogs": MessageLookupByLibrary.simpleMessage("Экспорт логов"),
    "exportSuccess": MessageLookupByLibrary.simpleMessage("Экспорт выполнен"),
    "expressiveScheme": MessageLookupByLibrary.simpleMessage("Экспрессивная"),
    "extend": MessageLookupByLibrary.simpleMessage("Расширение"),
    "extendMode": MessageLookupByLibrary.simpleMessage("Режим расширения"),
    "extendScript": MessageLookupByLibrary.simpleMessage("Скрипт расширения"),
    "externalController": MessageLookupByLibrary.simpleMessage(
      "Внешний контроллер",
    ),
    "externalControllerDesc": MessageLookupByLibrary.simpleMessage(
      "Внешний контроллер позволяет управлять ядром через порт 9090.",
    ),
    "externalControllerSecret": MessageLookupByLibrary.simpleMessage(
      "Секрет внешнего контроллера",
    ),
    "externalLink": MessageLookupByLibrary.simpleMessage("Внешняя ссылка"),
    "extraLarge": MessageLookupByLibrary.simpleMessage("Очень крупный"),
    "fade": MessageLookupByLibrary.simpleMessage("Растворение"),
    "failedCount": m38,
    "failedItem": m39,
    "fakeipFilter": MessageLookupByLibrary.simpleMessage("Фильтр Fake-IP"),
    "fakeipFilterMode": MessageLookupByLibrary.simpleMessage(
      "Режим фильтра Fake-IP",
    ),
    "fakeipFilterModeDesc": MessageLookupByLibrary.simpleMessage(
      "В режиме фильтра Fake-IP blacklist исключает совпадения, whitelist применяется только к ним, rule — по правилам.",
    ),
    "fakeipRange": MessageLookupByLibrary.simpleMessage("Диапазон Fake-IP"),
    "fakeipRange6": MessageLookupByLibrary.simpleMessage(
      "Диапазон Fake-IP (IPv6)",
    ),
    "fakeipTtl": MessageLookupByLibrary.simpleMessage("TTL Fake-IP"),
    "fallbackFilter": MessageLookupByLibrary.simpleMessage("Фильтр fallback"),
    "fidelityScheme": MessageLookupByLibrary.simpleMessage("Точная передача"),
    "file": MessageLookupByLibrary.simpleMessage("Файл"),
    "fileDesc": MessageLookupByLibrary.simpleMessage(
      "Загрузить файл профиля напрямую",
    ),
    "fileIsUpdate": MessageLookupByLibrary.simpleMessage(
      "Файл изменён. Сохранить изменения?",
    ),
    "filter": MessageLookupByLibrary.simpleMessage("Фильтр"),
    "filters": MessageLookupByLibrary.simpleMessage("Фильтры"),
    "finalConfig": MessageLookupByLibrary.simpleMessage(
      "Итоговая конфигурация",
    ),
    "findProcessMode": MessageLookupByLibrary.simpleMessage("Поиск процесса"),
    "floating": MessageLookupByLibrary.simpleMessage("Плавающая"),
    "followProfile": MessageLookupByLibrary.simpleMessage("Как в профиле"),
    "followSystem": MessageLookupByLibrary.simpleMessage("Как в системе"),
    "fontFamily": MessageLookupByLibrary.simpleMessage("Шрифт"),
    "fontSize": MessageLookupByLibrary.simpleMessage("Размер"),
    "forceDnsMapping": MessageLookupByLibrary.simpleMessage(
      "Принудительно для DNS-сопоставлений",
    ),
    "forceDnsMappingDesc": MessageLookupByLibrary.simpleMessage(
      "«Принудительно для DNS-сопоставлений» анализирует и соединения, домен которых получен из DNS-сопоставления.",
    ),
    "forceDomain": MessageLookupByLibrary.simpleMessage(
      "Принудительные домены",
    ),
    "forceDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Принудительные домены тоже анализируются; остальные соединения с доменом не затрагиваются.",
    ),
    "forceRestartCoreTip": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите принудительно перезапустить ядро?",
    ),
    "fruitSaladScheme": MessageLookupByLibrary.simpleMessage("Фруктовый микс"),
    "general": MessageLookupByLibrary.simpleMessage("Общие"),
    "geoResources": MessageLookupByLibrary.simpleMessage("Geo"),
    "geoSkipped": m40,
    "geoUpdated": m41,
    "geodataLoader": MessageLookupByLibrary.simpleMessage(
      "Geo: экономия памяти",
    ),
    "global": MessageLookupByLibrary.simpleMessage("Глобальный"),
    "go": MessageLookupByLibrary.simpleMessage("Перейти"),
    "goDownload": MessageLookupByLibrary.simpleMessage("Скачать"),
    "goToConfigureAddedRules": MessageLookupByLibrary.simpleMessage(
      "Перейти к настройке добавленных правил",
    ),
    "goToConfigureScript": MessageLookupByLibrary.simpleMessage(
      "Перейти к настройке скрипта",
    ),
    "hasCacheChange": MessageLookupByLibrary.simpleMessage(
      "Кэшировать изменения?",
    ),
    "hashByInUser": MessageLookupByLibrary.simpleMessage(
      "Хешировать по пользователю входящего подключения",
    ),
    "healthCheck": MessageLookupByLibrary.simpleMessage("Проверка состояния"),
    "helperCorruptTip": MessageLookupByLibrary.simpleMessage(
      "Служба Helper недоступна, поэтому TUN-режим включить нельзя. Переустановите FlClash.",
    ),
    "hideFromList": MessageLookupByLibrary.simpleMessage("Скрыть из списка"),
    "hideIp": MessageLookupByLibrary.simpleMessage("Скрыть IP"),
    "hidePassword": MessageLookupByLibrary.simpleMessage("Скрыть пароль"),
    "hideTimeoutProxies": MessageLookupByLibrary.simpleMessage(
      "Скрывать прокси с таймаутом",
    ),
    "hideTimeoutProxiesDesc": MessageLookupByLibrary.simpleMessage(
      "Не показывать прокси, у которых последний тест задержки завершился таймаутом",
    ),
    "hopInterval": MessageLookupByLibrary.simpleMessage("Интервал перескока"),
    "host": MessageLookupByLibrary.simpleMessage("Хост"),
    "hostname": MessageLookupByLibrary.simpleMessage("Имя хоста"),
    "hotkeyConflictWith": m42,
    "hotkeyDesc": MessageLookupByLibrary.simpleMessage(
      "Глобальные горячие клавиши работают, даже когда окно скрыто. Нажмите на действие, чтобы записать сочетание клавиш.",
    ),
    "hotkeyManagement": MessageLookupByLibrary.simpleMessage("Горячие клавиши"),
    "hotkeyNeedsModifier": m43,
    "hotkeyNotSet": MessageLookupByLibrary.simpleMessage("Не задано"),
    "hotkeyUnavailable": MessageLookupByLibrary.simpleMessage(
      "Не зарегистрировано: сочетание может быть занято другим приложением",
    ),
    "hours": MessageLookupByLibrary.simpleMessage("часов"),
    "hoursAgo": m44,
    "hoursAgoShort": m45,
    "hoursCount": m46,
    "icmpForwarding": MessageLookupByLibrary.simpleMessage("Пересылка ICMP"),
    "icon": MessageLookupByLibrary.simpleMessage("Значок"),
    "iconRecords": MessageLookupByLibrary.simpleMessage("История значков"),
    "iconSets": MessageLookupByLibrary.simpleMessage("Наборы значков"),
    "iconSetsEmptyTip": MessageLookupByLibrary.simpleMessage(
      "Наборов значков пока нет. Добавьте их в разделе «Ресурсы пользовательских профилей → Наборы значков»",
    ),
    "iconStyle": MessageLookupByLibrary.simpleMessage("Стиль значков"),
    "iconStyleFilled": MessageLookupByLibrary.simpleMessage("С подложкой"),
    "iconStyleHidden": MessageLookupByLibrary.simpleMessage("Скрыто"),
    "iconStylePlain": MessageLookupByLibrary.simpleMessage("Без подложки"),
    "iconUrl": MessageLookupByLibrary.simpleMessage("URL значка"),
    "ignoreBatteryOptimization": MessageLookupByLibrary.simpleMessage(
      "Игнорировать оптимизацию батареи",
    ),
    "import": MessageLookupByLibrary.simpleMessage("Импорт"),
    "importConfigInvalid": MessageLookupByLibrary.simpleMessage(
      "Этот файл не является конфигурацией, которую можно импортировать",
    ),
    "importConfigReplaceTip": MessageLookupByLibrary.simpleMessage(
      "Импорт заменит текущие группы прокси, правила и настройки этого профиля",
    ),
    "importFile": MessageLookupByLibrary.simpleMessage("Импорт из файла"),
    "importFromLink": MessageLookupByLibrary.simpleMessage("Импорт по ссылке"),
    "importUrl": MessageLookupByLibrary.simpleMessage("Импорт по URL"),
    "inbound": MessageLookupByLibrary.simpleMessage("Входящие"),
    "infiniteTime": MessageLookupByLibrary.simpleMessage("Бессрочно"),
    "init": MessageLookupByLibrary.simpleMessage("Инициализация"),
    "initFailed": MessageLookupByLibrary.simpleMessage("Не удалось запустить"),
    "initFailedTip": MessageLookupByLibrary.simpleMessage(
      "При запуске FlClash произошла ошибка, и работа не может быть продолжена. Скопируйте подробности, чтобы сообщить о проблеме. Если ошибка повторяется, очистка данных обычно позволяет снова запустить приложение.",
    ),
    "inputProxyGroupName": MessageLookupByLibrary.simpleMessage(
      "Введите название группы прокси",
    ),
    "inputRuleContent": MessageLookupByLibrary.simpleMessage(
      "Введите содержимое правила",
    ),
    "installedAppsPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "Разрешение на список приложений отклонено, поэтому установленные приложения недоступны. Предоставьте его вручную в системных настройках.",
    ),
    "installedAppsPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "Эта система не выдаёт список установленных приложений без разрешения. Предоставьте его, чтобы настроить прокси для отдельных приложений.",
    ),
    "installedAppsPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "Требуется разрешение на список приложений",
    ),
    "installedFonts": MessageLookupByLibrary.simpleMessage(
      "Установленные шрифты",
    ),
    "intelligentSelected": MessageLookupByLibrary.simpleMessage("Умный выбор"),
    "interfaceName": MessageLookupByLibrary.simpleMessage("Имя интерфейса"),
    "interfaceNameDesc": MessageLookupByLibrary.simpleMessage(
      "Имя интерфейса задаёт сетевой интерфейс для исходящих соединений.",
    ),
    "interfaceNameMode": MessageLookupByLibrary.simpleMessage(
      "Исходящий интерфейс",
    ),
    "interfaceNameModeClear": MessageLookupByLibrary.simpleMessage("Очистить"),
    "interfaceNameModeCustom": MessageLookupByLibrary.simpleMessage("Вручную"),
    "interfaceNameModeFollow": MessageLookupByLibrary.simpleMessage(
      "Как в конфигурации",
    ),
    "internet": MessageLookupByLibrary.simpleMessage("Интернет"),
    "interval": MessageLookupByLibrary.simpleMessage("Интервал"),
    "intranetIP": MessageLookupByLibrary.simpleMessage("Внутренний IP"),
    "invalidBackupFile": MessageLookupByLibrary.simpleMessage(
      "Недопустимый файл резервной копии",
    ),
    "invalidCidrContent": MessageLookupByLibrary.simpleMessage(
      "Введите диапазон IP в формате CIDR, например 192.168.0.0/16",
    ),
    "invalidDscpContent": MessageLookupByLibrary.simpleMessage(
      "Метка DSCP не может превышать 63",
    ),
    "invalidHostContent": MessageLookupByLibrary.simpleMessage(
      "Введите домен или IP-адрес",
    ),
    "invalidIconSet": MessageLookupByLibrary.simpleMessage(
      "Это не набор значков",
    ),
    "invalidLinkTip": MessageLookupByLibrary.simpleMessage(
      "Это не ссылка на подписку и не ссылка на прокси",
    ),
    "invalidListenContent": MessageLookupByLibrary.simpleMessage(
      "Введите адрес и порт, например 0.0.0.0:1053",
    ),
    "invalidNetworkContent": MessageLookupByLibrary.simpleMessage(
      "Поддерживаются только tcp и udp",
    ),
    "invalidPolicy": m47,
    "invalidPortRangeContent": MessageLookupByLibrary.simpleMessage(
      "Введите порт или диапазон, например 443 или 8000-9000",
    ),
    "invalidProfileQrcode": MessageLookupByLibrary.simpleMessage(
      "Этот QR-код не содержит ссылку на профиль",
    ),
    "invalidProxy": m48,
    "invalidProxyProvider": m49,
    "invalidRangeContent": MessageLookupByLibrary.simpleMessage(
      "Введите числа или диапазоны, например 80 или 8000-9000, через /",
    ),
    "invalidRuleSet": m50,
    "invalidSubRule": m51,
    "ipAddress": MessageLookupByLibrary.simpleMessage("IP-адрес"),
    "ipAsn": MessageLookupByLibrary.simpleMessage("ASN"),
    "ipFlagAbuser": MessageLookupByLibrary.simpleMessage("Злоупотребления"),
    "ipFlagProxy": MessageLookupByLibrary.simpleMessage("Прокси"),
    "ipFlagTor": MessageLookupByLibrary.simpleMessage("Tor"),
    "ipFlagVpn": MessageLookupByLibrary.simpleMessage("VPN"),
    "ipFlags": MessageLookupByLibrary.simpleMessage("Метки"),
    "ipOrganization": MessageLookupByLibrary.simpleMessage("Организация"),
    "ipPrivacyProtection": MessageLookupByLibrary.simpleMessage(
      "Скрывать данные IP",
    ),
    "ipQualityFailed": MessageLookupByLibrary.simpleMessage(
      "Не удалось определить тип IP",
    ),
    "ipQualityGood": MessageLookupByLibrary.simpleMessage("Хороший"),
    "ipQualityLevel": MessageLookupByLibrary.simpleMessage("Уровень"),
    "ipQualityNormal": MessageLookupByLibrary.simpleMessage("Обычный"),
    "ipQualityRetry": MessageLookupByLibrary.simpleMessage("Проверить снова"),
    "ipQualityRisky": MessageLookupByLibrary.simpleMessage("Рискованный"),
    "ipQualitySource": MessageLookupByLibrary.simpleMessage("Источник ответа"),
    "ipQualitySources": MessageLookupByLibrary.simpleMessage("Источники"),
    "ipRisk": MessageLookupByLibrary.simpleMessage("Риск IP"),
    "ipRiskAlert": MessageLookupByLibrary.simpleMessage(
      "Предупреждение о риске IP",
    ),
    "ipRiskAnonymousVpn": MessageLookupByLibrary.simpleMessage("Анонимный VPN"),
    "ipRiskBlacklist": MessageLookupByLibrary.simpleMessage(
      "Флаги чёрных списков",
    ),
    "ipRiskDataSource": MessageLookupByLibrary.simpleMessage("Источник данных"),
    "ipRiskDatacenter": MessageLookupByLibrary.simpleMessage("Дата-центр"),
    "ipRiskDisabled": MessageLookupByLibrary.simpleMessage(
      "Предупреждения о риске IP отключены",
    ),
    "ipRiskHigh": MessageLookupByLibrary.simpleMessage("Высокий"),
    "ipRiskHint": MessageLookupByLibrary.simpleMessage(
      "Введите публичный IP для проверки риска",
    ),
    "ipRiskHomeBroadband": MessageLookupByLibrary.simpleMessage(
      "Чистый нативный IP",
    ),
    "ipRiskHostingOrProxy": MessageLookupByLibrary.simpleMessage(
      "Хостинг или прокси",
    ),
    "ipRiskHostname": MessageLookupByLibrary.simpleMessage("Имя хоста"),
    "ipRiskInvalid": MessageLookupByLibrary.simpleMessage(
      "Введите корректный публичный IP-адрес",
    ),
    "ipRiskLow": MessageLookupByLibrary.simpleMessage("Низкий"),
    "ipRiskMedium": MessageLookupByLibrary.simpleMessage("Средний"),
    "ipRiskNoteAmount": MessageLookupByLibrary.simpleMessage(
      "Уровень риска трафика",
    ),
    "ipRiskNoteAmountHigh": MessageLookupByLibrary.simpleMessage("Высокий"),
    "ipRiskNoteAmountIsp": MessageLookupByLibrary.simpleMessage(
      "Уровень риска сети",
    ),
    "ipRiskNoteAmountLow": MessageLookupByLibrary.simpleMessage("Низкий"),
    "ipRiskNoteAmountMedium": MessageLookupByLibrary.simpleMessage("Средний"),
    "ipRiskNoteCommercialServer": MessageLookupByLibrary.simpleMessage(
      "Коммерческий сервер",
    ),
    "ipRiskNoteConnection": MessageLookupByLibrary.simpleMessage(
      "Тип подключения",
    ),
    "ipRiskNoteDirect": m52,
    "ipRiskNoteFootnote": MessageLookupByLibrary.simpleMessage(
      "Данные предоставлены Scamalytics только для справки.",
    ),
    "ipRiskNoteGeneric": MessageLookupByLibrary.simpleMessage(
      "Оценка основана на владельце сети, признаках хостинга, прокси-флагах и чёрных списках.",
    ),
    "ipRiskNoteIndirect": m53,
    "ipRiskNoteOwner": MessageLookupByLibrary.simpleMessage("Владелец IP"),
    "ipRiskNoteProxying": MessageLookupByLibrary.simpleMessage(
      "Подключения этого типа могут пересылать или проксировать чужой трафик.",
    ),
    "ipRiskNoteShare": MessageLookupByLibrary.simpleMessage(
      "Доля прокси / подозрительного трафика",
    ),
    "ipRiskNoteShareAlmostAll": MessageLookupByLibrary.simpleMessage(
      "Почти весь",
    ),
    "ipRiskNoteShareLittle": MessageLookupByLibrary.simpleMessage("Малая"),
    "ipRiskNoteShareSome": MessageLookupByLibrary.simpleMessage("Часть"),
    "ipRiskNoteTitle": MessageLookupByLibrary.simpleMessage("Основание оценки"),
    "ipRiskNoteWarningHigh": MessageLookupByLibrary.simpleMessage(
      "Этот IP несёт высокий риск мошенничества или злоупотреблений.",
    ),
    "ipRiskNoteWarningVeryHigh": MessageLookupByLibrary.simpleMessage(
      "Этот IP несёт очень высокий риск мошенничества или злоупотреблений.",
    ),
    "ipRiskProxyTypes": MessageLookupByLibrary.simpleMessage("Типы прокси"),
    "ipRiskPublicProxy": MessageLookupByLibrary.simpleMessage(
      "Публичный прокси",
    ),
    "ipRiskResidentialProxy": MessageLookupByLibrary.simpleMessage(
      "Резидентский прокси",
    ),
    "ipRiskScore": MessageLookupByLibrary.simpleMessage("Оценка мошенничества"),
    "ipRiskSearchRobot": MessageLookupByLibrary.simpleMessage(
      "Поисковый робот",
    ),
    "ipRiskServer": MessageLookupByLibrary.simpleMessage("Сервер"),
    "ipRiskTorExit": MessageLookupByLibrary.simpleMessage("Выходной узел Tor"),
    "ipRiskUnavailable": MessageLookupByLibrary.simpleMessage(
      "Сведения о риске IP недоступны",
    ),
    "ipRiskVeryHigh": MessageLookupByLibrary.simpleMessage("Очень высокий"),
    "ipRiskWebProxy": MessageLookupByLibrary.simpleMessage("Веб-прокси"),
    "ipSourceIpMismatch": MessageLookupByLibrary.simpleMessage(
      "Другой исходящий IP",
    ),
    "ipSourceNoType": MessageLookupByLibrary.simpleMessage("Тип не определён"),
    "ipSourceRateLimited": MessageLookupByLibrary.simpleMessage(
      "Лимит запросов",
    ),
    "ipType": MessageLookupByLibrary.simpleMessage("Тип"),
    "ipTypeBusiness": MessageLookupByLibrary.simpleMessage("Бизнес"),
    "ipTypeHosting": MessageLookupByLibrary.simpleMessage("Дата-центр"),
    "ipTypeMobile": MessageLookupByLibrary.simpleMessage("Мобильная сеть"),
    "ipTypeResidential": MessageLookupByLibrary.simpleMessage("Домашний"),
    "ipVersion": MessageLookupByLibrary.simpleMessage("Версия IP"),
    "ipv6Desc": MessageLookupByLibrary.simpleMessage(
      "Управляет разрешением и обработкой IPv6 в ядре; при выключении DNS-V6 также принудительно отключается, но трафик по IPv6-адресу в обход DNS может идти напрямую.",
    ),
    "ipv6InboundDesc": MessageLookupByLibrary.simpleMessage(
      "При включённом IPv6 VPN принимает входящий IPv6.",
    ),
    "ipv6Timeout": MessageLookupByLibrary.simpleMessage("Тайм-аут IPv6 (мс)"),
    "isp": MessageLookupByLibrary.simpleMessage("Провайдер"),
    "itemsCount": m54,
    "ja": MessageLookupByLibrary.simpleMessage("Японский"),
    "justNow": MessageLookupByLibrary.simpleMessage("Только что"),
    "keepAliveIdle": MessageLookupByLibrary.simpleMessage(
      "Простой TCP keep-alive",
    ),
    "keepAliveIntervalDesc": MessageLookupByLibrary.simpleMessage(
      "Интервал TCP keep-alive",
    ),
    "key": MessageLookupByLibrary.simpleMessage("Ключ"),
    "label": MessageLookupByLibrary.simpleMessage("Метка"),
    "language": MessageLookupByLibrary.simpleMessage("Язык"),
    "large": MessageLookupByLibrary.simpleMessage("Крупный"),
    "lastUpdated": MessageLookupByLibrary.simpleMessage("Последнее обновление"),
    "launchInterrupted": MessageLookupByLibrary.simpleMessage(
      "Запуск не завершён",
    ),
    "launchInterruptedTip": MessageLookupByLibrary.simpleMessage(
      "В прошлый раз приложение неожиданно завершилось во время запуска. Автоматическая настройка для этого запуска пропущена; вы можете запустить её вручную.",
    ),
    "layout": MessageLookupByLibrary.simpleMessage("Макет"),
    "light": MessageLookupByLibrary.simpleMessage("Светлая"),
    "lineIssueTip": m55,
    "lineWrap": MessageLookupByLibrary.simpleMessage("Перенос строк"),
    "link": MessageLookupByLibrary.simpleMessage("Ссылка"),
    "linkDesc": MessageLookupByLibrary.simpleMessage(
      "Получить профиль по ссылке на подписку или на прокси",
    ),
    "list": MessageLookupByLibrary.simpleMessage("Список"),
    "listen": MessageLookupByLibrary.simpleMessage("Прослушивание"),
    "listenRoutingMark": MessageLookupByLibrary.simpleMessage(
      "Метка маршрутизации",
    ),
    "listenRoutingMarkDesc": MessageLookupByLibrary.simpleMessage(
      "Метка маршрутизации действует только в Linux.",
    ),
    "liveConnections": MessageLookupByLibrary.simpleMessage(
      "Активные соединения",
    ),
    "loading": MessageLookupByLibrary.simpleMessage("Загрузка…"),
    "local": MessageLookupByLibrary.simpleMessage("Локально"),
    "localImage": MessageLookupByLibrary.simpleMessage("Локальное изображение"),
    "localNetworkDeniedTip": MessageLookupByLibrary.simpleMessage(
      "Доступ к локальной сети запрещён: используется стек gvisor, локальная сеть недоступна.",
    ),
    "localProfileNoUpdate": MessageLookupByLibrary.simpleMessage(
      "Локальный профиль (без обновления)",
    ),
    "localProxies": MessageLookupByLibrary.simpleMessage("Локальные прокси"),
    "locationPermission": MessageLookupByLibrary.simpleMessage(
      "Разрешение на геолокацию",
    ),
    "locationPermissionDeniedMessage": MessageLookupByLibrary.simpleMessage(
      "Разрешение на геолокацию отклонено, поэтому невозможно получить имя текущей сети Wi-Fi. Включите разрешение на геолокацию вручную в системных настройках.",
    ),
    "locationPermissionDesc": MessageLookupByLibrary.simpleMessage(
      "По требованию системы для получения имени сети Wi-Fi необходимо разрешение на геолокацию. На Android выберите «Разрешить всегда», иначе имя сети Wi-Fi нельзя получить, пока приложение в фоне.",
    ),
    "locationPermissionGuide": m56,
    "locationPermissionRequired": MessageLookupByLibrary.simpleMessage(
      "Требуется разрешение на геолокацию",
    ),
    "log": MessageLookupByLibrary.simpleMessage("Лог"),
    "logLevel": MessageLookupByLibrary.simpleMessage("Уровень логов"),
    "logcat": MessageLookupByLibrary.simpleMessage("Захват логов"),
    "logcatDesc": MessageLookupByLibrary.simpleMessage(
      "При отключении захвата логов раздел логов скрывается.",
    ),
    "logs": MessageLookupByLibrary.simpleMessage("Логи"),
    "logsAndDiagnostics": MessageLookupByLibrary.simpleMessage(
      "Логи и диагностика",
    ),
    "logsTest": MessageLookupByLibrary.simpleMessage("Тест логов"),
    "loopback": MessageLookupByLibrary.simpleMessage(
      "Снятие ограничения loopback для UWP",
    ),
    "loose": MessageLookupByLibrary.simpleMessage("Свободный"),
    "mainLink": MessageLookupByLibrary.simpleMessage("Основная ссылка"),
    "mainProfile": MessageLookupByLibrary.simpleMessage("Основной профиль"),
    "manualRefreshIp": MessageLookupByLibrary.simpleMessage("Обновить IP"),
    "matchSourceIp": MessageLookupByLibrary.simpleMessage(
      "Сопоставлять IP источника",
    ),
    "matchTarget": MessageLookupByLibrary.simpleMessage("MATCH-TARGET"),
    "maxFailedTimes": MessageLookupByLibrary.simpleMessage(
      "Макс. число неудач",
    ),
    "maxLengthTip": m57,
    "maximize": MessageLookupByLibrary.simpleMessage("Развернуть"),
    "memoryAppResident": MessageLookupByLibrary.simpleMessage(
      "Резидентная память",
    ),
    "memoryAppShared": MessageLookupByLibrary.simpleMessage(
      "Приложение и общая",
    ),
    "memoryCoreHeapIdle": MessageLookupByLibrary.simpleMessage(
      "Свободная куча",
    ),
    "memoryCoreHeapInuse": MessageLookupByLibrary.simpleMessage(
      "Используемая куча",
    ),
    "memoryCoreNotRunning": MessageLookupByLibrary.simpleMessage(
      "Ядро не запущено",
    ),
    "memoryCoreRuntime": MessageLookupByLibrary.simpleMessage(
      "Накладные расходы среды",
    ),
    "memoryCoreStack": MessageLookupByLibrary.simpleMessage("Стеки горутин"),
    "memoryEstimateDesc": MessageLookupByLibrary.simpleMessage(
      "Оценка по резидентной памяти процессов; может отличаться от данных системы.",
    ),
    "memoryEstimateSharedDesc": MessageLookupByLibrary.simpleMessage(
      "Ядро работает в процессе приложения. Его доля оценивается по статистике среды выполнения, остальное относится к приложению и общей памяти.",
    ),
    "memoryInfo": MessageLookupByLibrary.simpleMessage("Память"),
    "memoryReleased": MessageLookupByLibrary.simpleMessage(
      "Память освобождена",
    ),
    "memoryReleasedSize": m58,
    "messageTest": MessageLookupByLibrary.simpleMessage("Тест сообщения"),
    "messageTestTip": MessageLookupByLibrary.simpleMessage("Это сообщение."),
    "min": MessageLookupByLibrary.simpleMessage("Минимальный"),
    "minimize": MessageLookupByLibrary.simpleMessage("Свернуть"),
    "minimizeOnExit": MessageLookupByLibrary.simpleMessage(
      "Сворачивать при выходе",
    ),
    "minutesAgo": m59,
    "minutesAgoShort": m60,
    "mixedPort": MessageLookupByLibrary.simpleMessage("Смешанный порт"),
    "mode": MessageLookupByLibrary.simpleMessage("Режим"),
    "monochromeScheme": MessageLookupByLibrary.simpleMessage("Монохром"),
    "monthsAgo": m61,
    "monthsAgoShort": m62,
    "more": MessageLookupByLibrary.simpleMessage("Ещё"),
    "moreIpInfo": MessageLookupByLibrary.simpleMessage("Подробнее об IP"),
    "mtu": MessageLookupByLibrary.simpleMessage("MTU"),
    "name": MessageLookupByLibrary.simpleMessage("Название"),
    "navigationBarStyle": MessageLookupByLibrary.simpleMessage("Нижняя панель"),
    "network": MessageLookupByLibrary.simpleMessage("Сеть"),
    "networkAccessDeniedError": m63,
    "networkBadResponseError": m64,
    "networkCancelledError": MessageLookupByLibrary.simpleMessage(
      "Запрос отменён",
    ),
    "networkConnectionError": MessageLookupByLibrary.simpleMessage(
      "Не удалось подключиться к серверу. Проверьте подключение к сети или настройки прокси",
    ),
    "networkDetection": MessageLookupByLibrary.simpleMessage("Проверка сети"),
    "networkErrorRetryLater": MessageLookupByLibrary.simpleMessage(
      "Ошибка сети, попробуйте позже",
    ),
    "networkHostLookupError": MessageLookupByLibrary.simpleMessage(
      "Не удалось определить адрес сервера. Проверьте правильность URL и работу DNS",
    ),
    "networkInterface": MessageLookupByLibrary.simpleMessage(
      "Сетевой интерфейс",
    ),
    "networkInterfaceUnavailable": MessageLookupByLibrary.simpleMessage(
      "недоступен",
    ),
    "networkName": MessageLookupByLibrary.simpleMessage("Имя сети"),
    "networkNotFoundError": m65,
    "networkRateLimitedError": MessageLookupByLibrary.simpleMessage(
      "Слишком много запросов (HTTP 429). Подождите немного и повторите попытку",
    ),
    "networkRequestFailed": m66,
    "networkSecret": MessageLookupByLibrary.simpleMessage("Секрет сети"),
    "networkServerError": m67,
    "networkSpeed": MessageLookupByLibrary.simpleMessage("Скорость сети"),
    "networkTimeoutError": MessageLookupByLibrary.simpleMessage(
      "Время ожидания запроса истекло. Проверьте сеть или прокси и повторите попытку",
    ),
    "networkTlsError": MessageLookupByLibrary.simpleMessage(
      "Не удалось установить защищённое соединение. Сертификат сервера может быть недействителен, или соединение перехватывается",
    ),
    "networkType": MessageLookupByLibrary.simpleMessage("Тип сети"),
    "neutralScheme": MessageLookupByLibrary.simpleMessage("Нейтральная"),
    "nextMatch": MessageLookupByLibrary.simpleMessage("Следующее совпадение"),
    "no": MessageLookupByLibrary.simpleMessage("Нет"),
    "noData": MessageLookupByLibrary.simpleMessage("Нет данных"),
    "noInfo": MessageLookupByLibrary.simpleMessage("Нет информации"),
    "noLongerRemind": MessageLookupByLibrary.simpleMessage(
      "Больше не напоминать",
    ),
    "noNetwork": MessageLookupByLibrary.simpleMessage("Нет сети"),
    "noNetworkApp": MessageLookupByLibrary.simpleMessage("Приложения без сети"),
    "noRecords": MessageLookupByLibrary.simpleMessage("Записей пока нет"),
    "noResolve": MessageLookupByLibrary.simpleMessage("Не разрешать IP"),
    "noResolveHostname": MessageLookupByLibrary.simpleMessage(
      "Не разрешать имя хоста",
    ),
    "noSearchResults": MessageLookupByLibrary.simpleMessage(
      "Ничего не найдено",
    ),
    "nodes": MessageLookupByLibrary.simpleMessage("Узлы"),
    "nonTextProviderFile": MessageLookupByLibrary.simpleMessage(
      "Этот внешний ресурс не является текстовым файлом",
    ),
    "none": MessageLookupByLibrary.simpleMessage("Нет"),
    "notSelectedTip": MessageLookupByLibrary.simpleMessage(
      "Текущую группу прокси нельзя выбрать",
    ),
    "ntpInterval": MessageLookupByLibrary.simpleMessage(
      "Интервал синхронизации (минуты)",
    ),
    "ntpStatusDesc": MessageLookupByLibrary.simpleMessage(
      "NTP берёт время с NTP-сервера, а не из системных часов.",
    ),
    "nullProfileDesc": MessageLookupByLibrary.simpleMessage(
      "Добавьте профиль, чтобы начать",
    ),
    "nullTip": m68,
    "numberRangeTip": m69,
    "numberTip": m70,
    "obfs": MessageLookupByLibrary.simpleMessage("Обфускация"),
    "obfsHost": MessageLookupByLibrary.simpleMessage("Хост обфускации"),
    "obfsMode": MessageLookupByLibrary.simpleMessage("Режим обфускации"),
    "obfsParam": MessageLookupByLibrary.simpleMessage("Параметр обфускации"),
    "obfsPassword": MessageLookupByLibrary.simpleMessage("Пароль обфускации"),
    "onDemand": MessageLookupByLibrary.simpleMessage("По условию"),
    "onDemandDesc": MessageLookupByLibrary.simpleMessage(
      "«По условию» приостанавливает прокси в исключённых сетях Wi-Fi.",
    ),
    "onlyStatisticsProxy": MessageLookupByLibrary.simpleMessage(
      "Учитывать только трафик прокси",
    ),
    "operatorOrAsn": MessageLookupByLibrary.simpleMessage("Владелец / ASN"),
    "optional": MessageLookupByLibrary.simpleMessage("Необязательно"),
    "options": MessageLookupByLibrary.simpleMessage("Опции"),
    "organizationDomain": MessageLookupByLibrary.simpleMessage(
      "Домен организации",
    ),
    "other": MessageLookupByLibrary.simpleMessage("Другое"),
    "otherContributors": MessageLookupByLibrary.simpleMessage(
      "Другие участники",
    ),
    "outbound": MessageLookupByLibrary.simpleMessage("Исходящие"),
    "outboundIp": MessageLookupByLibrary.simpleMessage("Исходящий IP"),
    "outboundMode": MessageLookupByLibrary.simpleMessage(
      "Режим исходящего трафика",
    ),
    "outboundMultiplex": MessageLookupByLibrary.simpleMessage(
      "Мультиплексирование",
    ),
    "outboundOverrideCleared": m71,
    "outboundOverrideInvalidInt": m72,
    "outboundOverrideNoProfile": MessageLookupByLibrary.simpleMessage(
      "Нет активного профиля для применения",
    ),
    "outboundOverrideRolledBack": MessageLookupByLibrary.simpleMessage(
      "Не удалось применить переопределение исходящих; настройки откачены",
    ),
    "outboundOverrideSaved": m73,
    "outboundUdpOverTcp": MessageLookupByLibrary.simpleMessage("UDP over TCP"),
    "outboundUdpSupport": MessageLookupByLibrary.simpleMessage(
      "Поддержка UDP (udp: true)",
    ),
    "outboundUnset": MessageLookupByLibrary.simpleMessage("Не задано"),
    "overrideConfig": MessageLookupByLibrary.simpleMessage(
      "Переопределить конфиг",
    ),
    "overrideDestination": MessageLookupByLibrary.simpleMessage(
      "Подменять адрес назначения",
    ),
    "overrideDestinationDesc": MessageLookupByLibrary.simpleMessage(
      "«Подменять адрес назначения» подключается к обнаруженному домену вместо исходного адреса.",
    ),
    "overrideEntries": MessageLookupByLibrary.simpleMessage(
      "Переопределяемые параметры",
    ),
    "palette": MessageLookupByLibrary.simpleMessage("Палитра"),
    "parsePureIp": MessageLookupByLibrary.simpleMessage("Разбирать чистые IP"),
    "parsePureIpDesc": MessageLookupByLibrary.simpleMessage(
      "«Разбирать чистые IP» анализирует соединения, у которых есть только IP-адрес.",
    ),
    "password": MessageLookupByLibrary.simpleMessage("Пароль"),
    "paste": MessageLookupByLibrary.simpleMessage("Вставить"),
    "peers": MessageLookupByLibrary.simpleMessage("Пиры"),
    "pickFromAlbum": MessageLookupByLibrary.simpleMessage("Выбрать из галереи"),
    "pinWindow": MessageLookupByLibrary.simpleMessage(
      "Закрепить поверх всех окон",
    ),
    "pleaseBindWebDAV": MessageLookupByLibrary.simpleMessage(
      "Привяжите WebDAV",
    ),
    "pleaseEnterScriptName": MessageLookupByLibrary.simpleMessage(
      "Введите название скрипта",
    ),
    "pleaseUploadValidQrcode": MessageLookupByLibrary.simpleMessage(
      "Загрузите корректный QR-код",
    ),
    "plugin": MessageLookupByLibrary.simpleMessage("Плагин"),
    "pluginHost": MessageLookupByLibrary.simpleMessage("Хост плагина"),
    "pluginMode": MessageLookupByLibrary.simpleMessage("Режим плагина"),
    "port": MessageLookupByLibrary.simpleMessage("Порт"),
    "portConflictTip": MessageLookupByLibrary.simpleMessage(
      "Введите другой порт",
    ),
    "portHopping": MessageLookupByLibrary.simpleMessage("Перескок портов"),
    "portTip": m74,
    "ports": MessageLookupByLibrary.simpleMessage("Порты"),
    "preSharedKey": MessageLookupByLibrary.simpleMessage("Общий ключ"),
    "prerequisites": MessageLookupByLibrary.simpleMessage(
      "Предварительные условия",
    ),
    "pressKeyboard": MessageLookupByLibrary.simpleMessage(
      "Нажмите сочетание клавиш",
    ),
    "preview": MessageLookupByLibrary.simpleMessage("Предпросмотр"),
    "previousMatch": MessageLookupByLibrary.simpleMessage(
      "Предыдущее совпадение",
    ),
    "privateIp": MessageLookupByLibrary.simpleMessage("Локальный IP"),
    "privateKey": MessageLookupByLibrary.simpleMessage("Закрытый ключ"),
    "privateKeyPassphrase": MessageLookupByLibrary.simpleMessage(
      "Пароль закрытого ключа",
    ),
    "process": MessageLookupByLibrary.simpleMessage("Процесс"),
    "profile": MessageLookupByLibrary.simpleMessage("Профиль"),
    "profileAutoUpdateIntervalInvalidValidationDesc":
        MessageLookupByLibrary.simpleMessage("Введите корректный интервал"),
    "profileAutoUpdateIntervalNullValidationDesc":
        MessageLookupByLibrary.simpleMessage("Введите интервал автообновления"),
    "profileGroup": MessageLookupByLibrary.simpleMessage("Группа"),
    "profileGroupAgeKeyTooltip": MessageLookupByLibrary.simpleMessage(
      "Указать приватный ключ age для этой ссылки",
    ),
    "profileGroupDesc": MessageLookupByLibrary.simpleMessage(
      "Объединить несколько профилей с независимым обновлением",
    ),
    "profileGroupFailed": MessageLookupByLibrary.simpleMessage("Ошибка"),
    "profileGroupMembersEmpty": MessageLookupByLibrary.simpleMessage(
      "Выберите основной профиль",
    ),
    "profileGroupName": MessageLookupByLibrary.simpleMessage("Имя группы"),
    "profileGroupNoOtherProfiles": MessageLookupByLibrary.simpleMessage(
      "Нет доступных профилей. Сначала добавьте профиль.",
    ),
    "profileHasUpdate": MessageLookupByLibrary.simpleMessage(
      "Профиль изменён. Отключить автообновление?",
    ),
    "profileNameNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Введите название профиля",
    ),
    "profileSettingsDesc": MessageLookupByLibrary.simpleMessage(
      "Действует только для этого профиля; не добавленные параметры используют значения по умолчанию.",
    ),
    "profileUrlInvalidValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Введите корректный URL профиля",
    ),
    "profileUrlNullValidationDesc": MessageLookupByLibrary.simpleMessage(
      "Введите URL профиля",
    ),
    "profiles": MessageLookupByLibrary.simpleMessage("Профили"),
    "profilesSort": MessageLookupByLibrary.simpleMessage("Сортировка профилей"),
    "project": MessageLookupByLibrary.simpleMessage("Проект"),
    "protocol": MessageLookupByLibrary.simpleMessage("Протокол"),
    "protocolParam": MessageLookupByLibrary.simpleMessage("Параметр протокола"),
    "protocolParams": MessageLookupByLibrary.simpleMessage(
      "Изменение параметров",
    ),
    "protocolParamsAdd": MessageLookupByLibrary.simpleMessage(
      "Добавить протокол",
    ),
    "protocolParamsAddTitle": MessageLookupByLibrary.simpleMessage(
      "Выберите протоколы",
    ),
    "protocolParamsAddedBadge": MessageLookupByLibrary.simpleMessage(
      "Добавлен",
    ),
    "protocolParamsAgeUnsupported": MessageLookupByLibrary.simpleMessage(
      "Зашифрованные профили нельзя изменять автоматически",
    ),
    "protocolParamsAllAdded": MessageLookupByLibrary.simpleMessage(
      "Все три протокола уже добавлены",
    ),
    "protocolParamsCardSummary": m75,
    "protocolParamsCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "Пользовательские профили не поддерживаются",
    ),
    "protocolParamsDeleteConfirm": m76,
    "protocolParamsEmpty": MessageLookupByLibrary.simpleMessage(
      "В этом профиле нет правил параметров",
    ),
    "protocolParamsErrorInitialExceedsMax":
        MessageLookupByLibrary.simpleMessage(
          "Начальное окно не может превышать максимальное",
        ),
    "protocolParamsErrorIntegerOnly": MessageLookupByLibrary.simpleMessage(
      "Допускается только целое число",
    ),
    "protocolParamsErrorInvalidNumber": MessageLookupByLibrary.simpleMessage(
      "Введите только цифры без единиц и символов",
    ),
    "protocolParamsErrorNegative": MessageLookupByLibrary.simpleMessage(
      "Отрицательные значения не допускаются",
    ),
    "protocolParamsErrorOutOfRange": m77,
    "protocolParamsErrorTooSmall": MessageLookupByLibrary.simpleMessage(
      "Значение округляется до 0 (укажите 0, чтобы не задавать, или не менее 0.05)",
    ),
    "protocolParamsFileMissing": MessageLookupByLibrary.simpleMessage(
      "Файл профиля не найден",
    ),
    "protocolParamsHintIntDefault": m78,
    "protocolParamsHintMillisDefault": m79,
    "protocolParamsHintRate": MessageLookupByLibrary.simpleMessage(
      "МБ/с; пусто или 0 — не задавать",
    ),
    "protocolParamsHintWindow": MessageLookupByLibrary.simpleMessage(
      "МиБ; пусто или 0 — не задавать",
    ),
    "protocolParamsHintWindowDefault": m80,
    "protocolParamsHysteriaSingleWindowTip": MessageLookupByLibrary.simpleMessage(
      "Примечание: неизменённый mihomo 1.19.35 игнорирует одиночный recv-window-conn, если recv-window отсутствует или равен 0.",
    ),
    "protocolParamsHysteriaWindowTip": MessageLookupByLibrary.simpleMessage(
      "В mihomo recv-window-conn задаёт окно потока, а recv-window — соединения. Существующие up-speed / down-speed (включая merge-якоря) обновляются синхронно.",
    ),
    "protocolParamsLeaveBlankHint": MessageLookupByLibrary.simpleMessage(
      "Пустые поля и 0 не генерируются и не меняют значения в подписке. Переключатели протокола записываются всегда при наличии правила. Удаление не откатывает файл и не перезагружает ядро.",
    ),
    "protocolParamsNoProfile": MessageLookupByLibrary.simpleMessage(
      "Сначала выберите профиль",
    ),
    "protocolParamsPreviewBytes": m81,
    "protocolParamsPreviewRate": m82,
    "protocolParamsPreviewRateRounded": m83,
    "protocolParamsRawConfigLoadFailed": MessageLookupByLibrary.simpleMessage(
      "Не удалось прочитать число узлов; повторите",
    ),
    "protocolParamsRuleCount": m84,
    "protocolParamsSavedModified": m85,
    "protocolParamsSavedModifiedProfile": m86,
    "protocolParamsSavedNoChange": m87,
    "protocolParamsSavedNoChangeProfile": m88,
    "protocolParamsSavedProfileUnavailable":
        MessageLookupByLibrary.simpleMessage(
          "Профиль изменён или недоступен; изменения не сохранены",
        ),
    "protocolParamsSavedProviderRefreshed": m89,
    "protocolParamsSavedReloadFailed": MessageLookupByLibrary.simpleMessage(
      "Сохранено в файл, но перезагрузка не удалась; перезапустите ядро",
    ),
    "protocolParamsSavedRolledBack": m90,
    "protocolParamsUncachedProviders": m91,
    "protocolParamsUnsavedBadge": MessageLookupByLibrary.simpleMessage(
      "Не сохранено",
    ),
    "protocolParamsYamlInvalid": MessageLookupByLibrary.simpleMessage(
      "Не удалось разобрать YAML профиля; изменения не внесены",
    ),
    "protocolParamsZeroRttTip": MessageLookupByLibrary.simpleMessage(
      "Записывается всегда при добавлении правила ShadowQUIC; отключите при ошибках 0-RTT на сервере.",
    ),
    "protocolVersion": MessageLookupByLibrary.simpleMessage("Версия протокола"),
    "providerInUse": m92,
    "providerUrlTip": MessageLookupByLibrary.simpleMessage(
      "Поддерживаются только удалённые ресурсы",
    ),
    "providers": MessageLookupByLibrary.simpleMessage("Внешние ресурсы"),
    "provinceOrCity": MessageLookupByLibrary.simpleMessage("Область / город"),
    "proxies": MessageLookupByLibrary.simpleMessage("Прокси"),
    "proxiesCount": m93,
    "proxiesEmpty": MessageLookupByLibrary.simpleMessage("Список прокси пуст"),
    "proxiesProfileLabel": m94,
    "proxiesRemovedTip": m95,
    "proxiesReplacedTip": m96,
    "proxyChainAdd": MessageLookupByLibrary.simpleMessage("Добавить цепочку"),
    "proxyChainAddRelayHop": MessageLookupByLibrary.simpleMessage(
      "Добавить промежуточный этап",
    ),
    "proxyChainAdvancedSettings": MessageLookupByLibrary.simpleMessage(
      "Расширенные параметры проверки",
    ),
    "proxyChainApplyDefaultsToExisting": m97,
    "proxyChainAutoCheckHint": MessageLookupByLibrary.simpleMessage(
      "При 2 и более узлах на любом этапе mihomo автоматически включает URL-проверку по параметрам ниже.",
    ),
    "proxyChainAutoRemovedTip": m98,
    "proxyChainCombinationLimitTip": m99,
    "proxyChainConflictDerivedCollision": m100,
    "proxyChainConflictDuplicateChain": m101,
    "proxyChainConflictDuplicateProxy": m102,
    "proxyChainConflictReserved": m103,
    "proxyChainConflictWithGroup": m104,
    "proxyChainConflictWithNode": m105,
    "proxyChainCount": m106,
    "proxyChainCustomUnsupported": MessageLookupByLibrary.simpleMessage(
      "В пользовательских профилях dialer-proxy настраивается в редакторе профиля.",
    ),
    "proxyChainCustomizedTag": MessageLookupByLibrary.simpleMessage("Свои"),
    "proxyChainDefaultsSubtitle": MessageLookupByLibrary.simpleMessage(
      "Сохраняются для каждого профиля; при переключении восстанавливаются настройки профиля или значения по умолчанию.",
    ),
    "proxyChainDefaultsTitle": MessageLookupByLibrary.simpleMessage(
      "Параметры проверки по умолчанию",
    ),
    "proxyChainDeleteConfirm": m107,
    "proxyChainDerivedCountTip": m108,
    "proxyChainDualLimitTip": MessageLookupByLibrary.simpleMessage(
      "Когда с обеих сторон больше 1 узла, лимит — по 10 узлов с каждой стороны. Сначала удалите лишние узлы на другой стороне.",
    ),
    "proxyChainEmpty": MessageLookupByLibrary.simpleMessage(
      "В этом профиле нет цепочек прокси",
    ),
    "proxyChainEmptyExpectedStatusHint": MessageLookupByLibrary.simpleMessage(
      "Оставьте пустым, чтобы принимать любой код ответа HTTP",
    ),
    "proxyChainEntryGroupHint": MessageLookupByLibrary.simpleMessage(
      "На первом транзитном этапе можно выбирать узлы или прокси-группы; на последующих этапах и выходе — только узлы.",
    ),
    "proxyChainExternalChangedWarning": MessageLookupByLibrary.simpleMessage(
      "Эта цепочка была обновлена в фоне во время редактирования. Перезагрузите последнюю версию, чтобы не перезаписать удалённые узлы.",
    ),
    "proxyChainGroupEntryOnlyError": MessageLookupByLibrary.simpleMessage(
      "Прокси-группу можно выбрать только на первом транзитном этапе; последующие этапы и выход требуют конкретных узлов.",
    ),
    "proxyChainGroupTag": MessageLookupByLibrary.simpleMessage("Группа"),
    "proxyChainHighCountTip": MessageLookupByLibrary.simpleMessage(
      "Большое число комбинаций увеличивает время цикла проверки; увеличьте интервал.",
    ),
    "proxyChainHopCountSummary": m109,
    "proxyChainHopProgress": m110,
    "proxyChainHttpUrlWarning": MessageLookupByLibrary.simpleMessage(
      "Рекомендуется HTTPS: некоторые провайдеры перехватывают повторные HTTP-запросы.",
    ),
    "proxyChainIntervalSeconds": MessageLookupByLibrary.simpleMessage(
      "Интервал (с)",
    ),
    "proxyChainIntervalWarning": MessageLookupByLibrary.simpleMessage(
      "Интервал меньше 15 с увеличивает расход батареи и часто опрашивает выходной сервер.",
    ),
    "proxyChainLandingNodes": MessageLookupByLibrary.simpleMessage(
      "Выходные узлы",
    ),
    "proxyChainLazy": MessageLookupByLibrary.simpleMessage("Ленивая проверка"),
    "proxyChainLazyDesc": MessageLookupByLibrary.simpleMessage(
      "Не выполнять фоновые проверки без активного трафика",
    ),
    "proxyChainMaxHopsTip": m111,
    "proxyChainMissingNodeTag": MessageLookupByLibrary.simpleMessage(
      "Отсутствует",
    ),
    "proxyChainName": MessageLookupByLibrary.simpleMessage("Имя цепочки"),
    "proxyChainNameConflictTip": m112,
    "proxyChainNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "Имя конфликтует с существующей цепочкой, узлом или группой",
    ),
    "proxyChainNameRequired": MessageLookupByLibrary.simpleMessage(
      "Введите имя цепочки",
    ),
    "proxyChainNoProfile": MessageLookupByLibrary.simpleMessage(
      "Сначала добавьте или выберите профиль",
    ),
    "proxyChainNodesOverlapError": MessageLookupByLibrary.simpleMessage(
      "Один и тот же узел нельзя использовать на нескольких этапах цепочки.",
    ),
    "proxyChainNodesPrunedTip": m113,
    "proxyChainNodesRequired": MessageLookupByLibrary.simpleMessage(
      "Выберите хотя бы по одному узлу для каждого этапа",
    ),
    "proxyChainNonNegativeIntError": m114,
    "proxyChainOverwriteConfirm": MessageLookupByLibrary.simpleMessage(
      "Цепочка изменилась в фоне во время редактирования. Перезаписать её текущими изменениями?",
    ),
    "proxyChainPickTestUrl": MessageLookupByLibrary.simpleMessage(
      "Выбрать URL проверки",
    ),
    "proxyChainRelayHopLabel": m115,
    "proxyChainRelayNodes": MessageLookupByLibrary.simpleMessage(
      "Промежуточные узлы",
    ),
    "proxyChainReloadLatest": MessageLookupByLibrary.simpleMessage(
      "Перезагрузить",
    ),
    "proxyChainRemoveHop": MessageLookupByLibrary.simpleMessage("Удалить этап"),
    "proxyChainResetToProfileDefaults": MessageLookupByLibrary.simpleMessage(
      "Сбросить к настройкам профиля",
    ),
    "proxyChainRestoreDefaults": MessageLookupByLibrary.simpleMessage(
      "Сбросить по умолчанию",
    ),
    "proxyChainRulesAffectedTip": m116,
    "proxyChainScriptEvalFailedTip": m117,
    "proxyChainSelectNodes": MessageLookupByLibrary.simpleMessage(
      "Выбрать узлы",
    ),
    "proxyChainSelectedCount": m118,
    "proxyChainSingleNodeHint": MessageLookupByLibrary.simpleMessage(
      "Если на каждом этапе выбран 1 узел, автопроверка URL не выполняется.",
    ),
    "proxyChainSinglePathTag": MessageLookupByLibrary.simpleMessage(
      "Один маршрут",
    ),
    "proxyChainSkippedEmptyTip": MessageLookupByLibrary.simpleMessage(
      "Подписка не вернула узлов; автоочистка цепочек пропущена.",
    ),
    "proxyChainSkippedShrinkTip": m119,
    "proxyChainStrategy": MessageLookupByLibrary.simpleMessage(
      "Стратегия выбора",
    ),
    "proxyChainStrategyFallback": MessageLookupByLibrary.simpleMessage(
      "Резерв (по порядку)",
    ),
    "proxyChainStrategyFallbackDesc": MessageLookupByLibrary.simpleMessage(
      "Держит первый узел до сбоя, затем переключается по порядку (чисто UDP-сбои не запускают перепроверку).",
    ),
    "proxyChainStrategyUrlTest": MessageLookupByLibrary.simpleMessage(
      "URL-тест (мин. задержка)",
    ),
    "proxyChainStrategyUrlTestDesc": MessageLookupByLibrary.simpleMessage(
      "Переключается на узел с меньшей задержкой сверх допуска (плановая проверка может запаздывать до 10 с).",
    ),
    "proxyChainTestSettings": MessageLookupByLibrary.simpleMessage(
      "Параметры проверки",
    ),
    "proxyChainTimeoutBelowDialWarning": MessageLookupByLibrary.simpleMessage(
      "Тайм-аут меньше 5500 мс: при зависании соединения (5 с) счётчик ошибок может сбрасываться до переключения.",
    ),
    "proxyChainTimeoutMillis": MessageLookupByLibrary.simpleMessage(
      "Тайм-аут (мс)",
    ),
    "proxyChainTimeoutWarning": MessageLookupByLibrary.simpleMessage(
      "Тайм-аут больше интервала проверки; переключение может задерживаться.",
    ),
    "proxyChainToleranceMillis": MessageLookupByLibrary.simpleMessage(
      "Допуск (мс)",
    ),
    "proxyChainUsingDefaultsTag": MessageLookupByLibrary.simpleMessage(
      "По умолч.",
    ),
    "proxyChains": MessageLookupByLibrary.simpleMessage("Цепочки прокси"),
    "proxyGroup": MessageLookupByLibrary.simpleMessage("Группа прокси"),
    "proxyGroupEmpty": MessageLookupByLibrary.simpleMessage(
      "Группа прокси пуста",
    ),
    "proxyGroupInUse": m120,
    "proxyGroupNameDuplicate": MessageLookupByLibrary.simpleMessage(
      "Название группы прокси уже используется",
    ),
    "proxyProviders": MessageLookupByLibrary.simpleMessage("Провайдеры прокси"),
    "proxyProvidersEmpty": MessageLookupByLibrary.simpleMessage(
      "Список провайдеров прокси пуст",
    ),
    "proxyProvidersNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Провайдеры прокси не могут быть пустыми",
    ),
    "proxyType": MessageLookupByLibrary.simpleMessage("Тип прокси"),
    "pruneCache": MessageLookupByLibrary.simpleMessage("Очистить кэш"),
    "publicKey": MessageLookupByLibrary.simpleMessage("Открытый ключ"),
    "pureBlack": MessageLookupByLibrary.simpleMessage("Чисто чёрный"),
    "pureBlackMode": MessageLookupByLibrary.simpleMessage("Чисто чёрный режим"),
    "qrcode": MessageLookupByLibrary.simpleMessage("QR-код"),
    "qrcodeDesc": MessageLookupByLibrary.simpleMessage(
      "Сканируйте QR-код, чтобы получить профиль",
    ),
    "quickActions": MessageLookupByLibrary.simpleMessage("Быстрые действия"),
    "quickEdit": MessageLookupByLibrary.simpleMessage("Быстрое редактирование"),
    "rainbowScheme": MessageLookupByLibrary.simpleMessage("Радуга"),
    "recentRequests": MessageLookupByLibrary.simpleMessage("Последние запросы"),
    "recommendedIcons": MessageLookupByLibrary.simpleMessage("Рекомендуемые"),
    "redirPort": MessageLookupByLibrary.simpleMessage("Порт Redir"),
    "redo": MessageLookupByLibrary.simpleMessage("Повторить"),
    "regex": MessageLookupByLibrary.simpleMessage("Регулярное выражение"),
    "releaseMemory": MessageLookupByLibrary.simpleMessage("Освободить память"),
    "releaseMemoryFailed": MessageLookupByLibrary.simpleMessage(
      "Не удалось освободить память",
    ),
    "remote": MessageLookupByLibrary.simpleMessage("Удалённо"),
    "remoteDestination": MessageLookupByLibrary.simpleMessage(
      "Удалённое назначение",
    ),
    "remoteDnsResolve": MessageLookupByLibrary.simpleMessage(
      "Удалённое разрешение DNS",
    ),
    "remove": MessageLookupByLibrary.simpleMessage("Убрать"),
    "removeFromGroup": MessageLookupByLibrary.simpleMessage(
      "Удалить из группы",
    ),
    "rename": MessageLookupByLibrary.simpleMessage("Переименовать"),
    "replace": MessageLookupByLibrary.simpleMessage("Заменить"),
    "replaceAll": MessageLookupByLibrary.simpleMessage("Заменить все"),
    "request": MessageLookupByLibrary.simpleMessage("Запрос"),
    "requests": MessageLookupByLibrary.simpleMessage("Запросы"),
    "requestsAndUpdates": MessageLookupByLibrary.simpleMessage(
      "Запросы и обновления",
    ),
    "required": MessageLookupByLibrary.simpleMessage("Обязательно"),
    "reset": MessageLookupByLibrary.simpleMessage("Сброс"),
    "resetPageChangesTip": MessageLookupByLibrary.simpleMessage(
      "На этой странице есть изменения. Вы уверены, что хотите выполнить сброс?",
    ),
    "resetTip": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите выполнить сброс?",
    ),
    "resourceUpdateInterval": MessageLookupByLibrary.simpleMessage(
      "Интервал автообновления",
    ),
    "resourceUpdateIntervalTip": MessageLookupByLibrary.simpleMessage(
      "Интервал автообновления должен быть больше 0",
    ),
    "resources": MessageLookupByLibrary.simpleMessage("Ресурсы"),
    "respectRules": MessageLookupByLibrary.simpleMessage("Соблюдать правила"),
    "respectRulesDesc": MessageLookupByLibrary.simpleMessage(
      "«Соблюдать правила» направляет DNS-соединения по правилам; нужен Proxy Server Nameserver.",
    ),
    "restart": MessageLookupByLibrary.simpleMessage("Перезапустить"),
    "restartCoreTip": MessageLookupByLibrary.simpleMessage(
      "Вы уверены, что хотите перезапустить ядро?",
    ),
    "restore": MessageLookupByLibrary.simpleMessage("Восстановить"),
    "restoreAllData": MessageLookupByLibrary.simpleMessage(
      "Восстановить все данные",
    ),
    "restoreOnlyConfig": MessageLookupByLibrary.simpleMessage(
      "Восстановить только профили",
    ),
    "restoreStrategy": MessageLookupByLibrary.simpleMessage(
      "Стратегия восстановления",
    ),
    "restoreStrategyCompatible": MessageLookupByLibrary.simpleMessage(
      "Совместимость",
    ),
    "restoreStrategyOverride": MessageLookupByLibrary.simpleMessage(
      "Перезапись",
    ),
    "restoreSuccess": MessageLookupByLibrary.simpleMessage(
      "Восстановление выполнено",
    ),
    "retry": MessageLookupByLibrary.simpleMessage("Повторить"),
    "routeAddress": MessageLookupByLibrary.simpleMessage("Адреса маршрутов"),
    "routeExcludeAddress": MessageLookupByLibrary.simpleMessage(
      "Исключённые адреса маршрутов",
    ),
    "routingMark": MessageLookupByLibrary.simpleMessage("Метка маршрутизации"),
    "ru": MessageLookupByLibrary.simpleMessage("Русский"),
    "rule": MessageLookupByLibrary.simpleMessage("Правило"),
    "ruleActionAndDesc": MessageLookupByLibrary.simpleMessage(
      "Логическое правило AND",
    ),
    "ruleActionDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить полный домен",
    ),
    "ruleActionDomainKeywordDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить ключевое слово в домене",
    ),
    "ruleActionDomainRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по регулярному выражению домена",
    ),
    "ruleActionDomainSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить суффикс домена",
    ),
    "ruleActionDomainWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставление по маске; поддерживаются только * и ?",
    ),
    "ruleActionDscpDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить метку DSCP (только для входящих tproxy UDP)",
    ),
    "ruleActionDstPortDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон портов назначения",
    ),
    "ruleActionGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить код страны IP-адреса",
    ),
    "ruleActionGeositeDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить домены из Geosite",
    ),
    "ruleActionInNameDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить имя входящего подключения",
    ),
    "ruleActionInPortDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить входящий порт",
    ),
    "ruleActionInTypeDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить тип входящего подключения",
    ),
    "ruleActionInUserDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить имя пользователя входящего подключения; несколько имён разделяются /",
    ),
    "ruleActionIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить ASN, которой принадлежит IP",
    ),
    "ruleActionIpCidr6Desc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон IP-адресов; IP-CIDR6 — просто псевдоним",
    ),
    "ruleActionIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон IP-адресов",
    ),
    "ruleActionIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон суффиксов IP",
    ),
    "ruleActionMatchDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставляет все запросы, условия не нужны",
    ),
    "ruleActionNetworkDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить TCP или UDP",
    ),
    "ruleActionNotDesc": MessageLookupByLibrary.simpleMessage(
      "Логическое правило NOT",
    ),
    "ruleActionOrDesc": MessageLookupByLibrary.simpleMessage(
      "Логическое правило OR",
    ),
    "ruleActionProcessNameDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по имени процесса; на Android соответствует имени пакета",
    ),
    "ruleActionProcessNameRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по регулярному выражению имени процесса; на Android соответствует имени пакета",
    ),
    "ruleActionProcessNameWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по маске имени процесса; поддерживаются только * и ?",
    ),
    "ruleActionProcessPathDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по полному пути процесса",
    ),
    "ruleActionProcessPathRegexDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по регулярному выражению пути процесса",
    ),
    "ruleActionProcessPathWildcardDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить по маске пути процесса; поддерживаются только * и ?",
    ),
    "ruleActionRematchNameDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить имя повторного сопоставления; несколько имён разделяются /",
    ),
    "ruleActionRuleSetDesc": MessageLookupByLibrary.simpleMessage(
      "Ссылка на набор правил; требуется настроить rule-providers",
    ),
    "ruleActionSrcGeoipDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить код страны IP источника",
    ),
    "ruleActionSrcIpAsnDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить ASN IP источника",
    ),
    "ruleActionSrcIpCidrDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон IP-адресов источника",
    ),
    "ruleActionSrcIpSuffixDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон суффиксов IP источника",
    ),
    "ruleActionSrcPortDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить диапазон портов источника",
    ),
    "ruleActionSubRuleDesc": MessageLookupByLibrary.simpleMessage(
      "Переход к подправилу; обратите внимание на скобки",
    ),
    "ruleActionUidDesc": MessageLookupByLibrary.simpleMessage(
      "Сопоставить Linux USER ID",
    ),
    "ruleEmpty": MessageLookupByLibrary.simpleMessage("Правило пусто"),
    "ruleListInvalid": MessageLookupByLibrary.simpleMessage(
      "Правила должны быть YAML-списком, по одному правилу в элементе, например - DOMAIN,example.com,DIRECT",
    ),
    "ruleName": MessageLookupByLibrary.simpleMessage("Название правила"),
    "rulePresetBittorrentDirect": MessageLookupByLibrary.simpleMessage(
      "BitTorrent напрямую",
    ),
    "rulePresetBlockDot": MessageLookupByLibrary.simpleMessage(
      "Блокировать DNS over TLS",
    ),
    "rulePresetBlockLoopback": MessageLookupByLibrary.simpleMessage(
      "Защита от петли прокси",
    ),
    "rulePresetBlockQuic": MessageLookupByLibrary.simpleMessage(
      "Блокировать QUIC",
    ),
    "rulePresetBlockStun": MessageLookupByLibrary.simpleMessage(
      "Блокировать STUN",
    ),
    "rulePresetLanDirect": MessageLookupByLibrary.simpleMessage(
      "Локальная сеть напрямую",
    ),
    "rulePresetSystemServicesDirect": MessageLookupByLibrary.simpleMessage(
      "Apple и Microsoft напрямую",
    ),
    "ruleProviders": MessageLookupByLibrary.simpleMessage("Провайдеры правил"),
    "ruleSet": MessageLookupByLibrary.simpleMessage("Набор правил"),
    "ruleSetEmptyTip": MessageLookupByLibrary.simpleMessage(
      "В наборе правил нет пригодных записей",
    ),
    "ruleSetInvalidTip": MessageLookupByLibrary.simpleMessage(
      "Не удаётся прочитать этот файл mrs",
    ),
    "ruleSetMixedTip": MessageLookupByLibrary.simpleMessage(
      "Набор правил смешивает домены и диапазоны IP, поэтому его тип не определить",
    ),
    "ruleTarget": MessageLookupByLibrary.simpleMessage("Цель правила"),
    "ruleTextInvalid": MessageLookupByLibrary.simpleMessage(
      "Правило должно начинаться с поддерживаемого типа, например DOMAIN,example.com,DIRECT",
    ),
    "rules": MessageLookupByLibrary.simpleMessage("Правила"),
    "rulesCount": m121,
    "runTime": MessageLookupByLibrary.simpleMessage("Время работы"),
    "safeMode": MessageLookupByLibrary.simpleMessage("Безопасный режим"),
    "safeModeAppTitle": m122,
    "save": MessageLookupByLibrary.simpleMessage("Сохранить"),
    "saveChanges": MessageLookupByLibrary.simpleMessage("Сохранить изменения?"),
    "script": MessageLookupByLibrary.simpleMessage("Скрипт"),
    "scriptModeDesc": MessageLookupByLibrary.simpleMessage(
      "Режим скрипта: переписывает весь профиль скриптом расширения",
    ),
    "scrollToSelected": MessageLookupByLibrary.simpleMessage(
      "Прокрутить к выбранному",
    ),
    "search": MessageLookupByLibrary.simpleMessage("Поиск"),
    "seconds": MessageLookupByLibrary.simpleMessage("секунд"),
    "secondsCount": m123,
    "secretKey": MessageLookupByLibrary.simpleMessage("Ключ"),
    "sectionsInEffect": m124,
    "selectAll": MessageLookupByLibrary.simpleMessage("Выбрать всё"),
    "selectProfile": MessageLookupByLibrary.simpleMessage("Выбрать профиль"),
    "selectProxies": MessageLookupByLibrary.simpleMessage("Выбрать прокси"),
    "selectProxyProviders": MessageLookupByLibrary.simpleMessage(
      "Выбрать провайдеров прокси",
    ),
    "selectRuleSet": MessageLookupByLibrary.simpleMessage(
      "Выберите набор правил",
    ),
    "selectSplitStrategy": MessageLookupByLibrary.simpleMessage(
      "Выберите стратегию распределения",
    ),
    "selectSubRule": MessageLookupByLibrary.simpleMessage(
      "Выберите подправило",
    ),
    "selected": MessageLookupByLibrary.simpleMessage("Выбрано"),
    "selectedCountTitle": m125,
    "server": MessageLookupByLibrary.simpleMessage("Сервер"),
    "serviceAvailable": MessageLookupByLibrary.simpleMessage("Доступен"),
    "serviceBlocked": MessageLookupByLibrary.simpleMessage("Заблокировано"),
    "serviceCheck": MessageLookupByLibrary.simpleMessage("Проверить"),
    "serviceCheckAll": MessageLookupByLibrary.simpleMessage("Проверить все"),
    "serviceCheckedAt": m126,
    "serviceComingSoon": MessageLookupByLibrary.simpleMessage("Скоро появится"),
    "serviceDisallowedIsp": MessageLookupByLibrary.simpleMessage(
      "Недопустимый провайдер",
    ),
    "serviceFailed": MessageLookupByLibrary.simpleMessage("Ошибка проверки"),
    "serviceManage": MessageLookupByLibrary.simpleMessage(
      "Управление сервисами",
    ),
    "serviceOriginalsOnly": MessageLookupByLibrary.simpleMessage(
      "Только оригиналы",
    ),
    "servicePending": MessageLookupByLibrary.simpleMessage("Не проверено"),
    "serviceRestricted": MessageLookupByLibrary.simpleMessage(
      "Доступ ограничен",
    ),
    "serviceStatus": MessageLookupByLibrary.simpleMessage("Состояние сервисов"),
    "serviceUnavailable": MessageLookupByLibrary.simpleMessage("Недоступен"),
    "serviceUnsupportedRegion": MessageLookupByLibrary.simpleMessage(
      "Регион не поддерживается",
    ),
    "settingEntries": MessageLookupByLibrary.simpleMessage("параметры"),
    "settings": MessageLookupByLibrary.simpleMessage("Настройки"),
    "settingsCount": m127,
    "shareLinkUnreadable": m128,
    "shareLinksInvalid": MessageLookupByLibrary.simpleMessage(
      "Не удалось прочитать прокси из ссылок",
    ),
    "show": MessageLookupByLibrary.simpleMessage("Показать"),
    "showConnectionsInNavBar": MessageLookupByLibrary.simpleMessage(
      "Добавить активные соединения в меню",
    ),
    "showLess": MessageLookupByLibrary.simpleMessage("Свернуть"),
    "showMore": MessageLookupByLibrary.simpleMessage("Развернуть"),
    "showNotificationStopAction": MessageLookupByLibrary.simpleMessage(
      "Кнопка остановки в уведомлении",
    ),
    "showPassword": MessageLookupByLibrary.simpleMessage("Показать пароль"),
    "shrink": MessageLookupByLibrary.simpleMessage("Компактный"),
    "sidebarBlur": MessageLookupByLibrary.simpleMessage(
      "Размытие боковой панели",
    ),
    "sidebarBlurDesc": MessageLookupByLibrary.simpleMessage(
      "Показывать сквозь боковую панель размытый рабочий стол за окном",
    ),
    "silentLaunch": MessageLookupByLibrary.simpleMessage("Тихий запуск"),
    "silentLaunchDesc": MessageLookupByLibrary.simpleMessage(
      "Тихий запуск не показывает окно.",
    ),
    "singleAdd": MessageLookupByLibrary.simpleMessage("По одному"),
    "singleImport": MessageLookupByLibrary.simpleMessage("По одному"),
    "singleShareLinkOnly": MessageLookupByLibrary.simpleMessage(
      "Здесь укажите одну ссылку, несколько можно задать в быстром редактировании списка",
    ),
    "singleValueTip": m129,
    "size": MessageLookupByLibrary.simpleMessage("Размер"),
    "skipCertVerify": MessageLookupByLibrary.simpleMessage(
      "Пропускать проверку сертификата",
    ),
    "skipDomain": MessageLookupByLibrary.simpleMessage("Пропускаемые домены"),
    "skipDomainDesc": MessageLookupByLibrary.simpleMessage(
      "Обнаруженный домен из пропускаемых доменов не используется.",
    ),
    "skipDstAddress": MessageLookupByLibrary.simpleMessage(
      "Пропускаемые адреса назначения",
    ),
    "skipSrcAddress": MessageLookupByLibrary.simpleMessage(
      "Пропускаемые адреса источника",
    ),
    "slide": MessageLookupByLibrary.simpleMessage("Сдвиг"),
    "smuxMaxConnections": MessageLookupByLibrary.simpleMessage(
      "Макс. соединений",
    ),
    "smuxMaxStreams": MessageLookupByLibrary.simpleMessage("Макс. потоков"),
    "smuxMinStreams": MessageLookupByLibrary.simpleMessage("Мин. потоков"),
    "smuxOnlyTcp": MessageLookupByLibrary.simpleMessage("Only TCP"),
    "smuxProtocol": MessageLookupByLibrary.simpleMessage("Протокол"),
    "smuxStatistic": MessageLookupByLibrary.simpleMessage("Statistic"),
    "sniffProtocols": MessageLookupByLibrary.simpleMessage("Протоколы"),
    "sniffer": MessageLookupByLibrary.simpleMessage("Сниффер"),
    "snifferStatusDesc": MessageLookupByLibrary.simpleMessage(
      "Сниффер определяет домен по трафику TLS, HTTP и QUIC, чтобы правила могли его сопоставить.",
    ),
    "socksPort": MessageLookupByLibrary.simpleMessage("Порт SOCKS"),
    "sort": MessageLookupByLibrary.simpleMessage("Сортировка"),
    "sortBySpeed": MessageLookupByLibrary.simpleMessage("По скорости"),
    "sortByTime": MessageLookupByLibrary.simpleMessage("По времени"),
    "sortByTraffic": MessageLookupByLibrary.simpleMessage("По трафику"),
    "source": MessageLookupByLibrary.simpleMessage("Источник"),
    "sourceIp": MessageLookupByLibrary.simpleMessage("IP источника"),
    "specialProxy": MessageLookupByLibrary.simpleMessage("Специальный прокси"),
    "specialRules": MessageLookupByLibrary.simpleMessage("Специальные правила"),
    "speedStatistics": MessageLookupByLibrary.simpleMessage(
      "Статистика скорости",
    ),
    "splitStrategy": MessageLookupByLibrary.simpleMessage(
      "Стратегия распределения",
    ),
    "splitStrategyNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Стратегия распределения не может быть пустой",
    ),
    "ssidsEmpty": MessageLookupByLibrary.simpleMessage("Список SSID пуст"),
    "stackMode": MessageLookupByLibrary.simpleMessage("Режим стека"),
    "stackTrace": MessageLookupByLibrary.simpleMessage("Трассировка стека"),
    "standard": MessageLookupByLibrary.simpleMessage("Стандартный"),
    "standardModeDesc": MessageLookupByLibrary.simpleMessage(
      "Стандартный режим: добавляет правила поверх профиля",
    ),
    "start": MessageLookupByLibrary.simpleMessage("Старт"),
    "startFromScratch": MessageLookupByLibrary.simpleMessage("С нуля"),
    "startVpn": MessageLookupByLibrary.simpleMessage("Запуск VPN…"),
    "startupAndBackground": MessageLookupByLibrary.simpleMessage(
      "Запуск и фоновая работа",
    ),
    "staticShareLinkNoUpdate": MessageLookupByLibrary.simpleMessage(
      "Ссылка-узел (без обновления)",
    ),
    "status": MessageLookupByLibrary.simpleMessage("Статус"),
    "statusDesc": MessageLookupByLibrary.simpleMessage(
      "При отключённом DNS используется системный DNS.",
    ),
    "stop": MessageLookupByLibrary.simpleMessage("Стоп"),
    "stopVpn": MessageLookupByLibrary.simpleMessage("Остановка VPN…"),
    "strategy": MessageLookupByLibrary.simpleMessage("Стратегия"),
    "strictRoute": MessageLookupByLibrary.simpleMessage(
      "Строгая маршрутизация",
    ),
    "strictRouteDesc": MessageLookupByLibrary.simpleMessage(
      "Строгая маршрутизация не даёт трафику вроде DNS обходить TUN, но другие устройства перестают видеть это устройство.",
    ),
    "style": MessageLookupByLibrary.simpleMessage("Стиль"),
    "subLinkHint": MessageLookupByLibrary.simpleMessage(
      "Необязательно; при добавлении создаётся группа",
    ),
    "subLinks": MessageLookupByLibrary.simpleMessage("Дополнительные ссылки"),
    "subProfiles": MessageLookupByLibrary.simpleMessage(
      "Дополнительные профили",
    ),
    "subRule": MessageLookupByLibrary.simpleMessage("Подправило"),
    "subRuleEmpty": MessageLookupByLibrary.simpleMessage("Подправило пусто"),
    "subRuleNotEmpty": MessageLookupByLibrary.simpleMessage(
      "Подправило не может быть пустым",
    ),
    "submit": MessageLookupByLibrary.simpleMessage("Отправить"),
    "subscriptionInfo": MessageLookupByLibrary.simpleMessage(
      "Информация о подписке",
    ),
    "sudoPasswordTitle": MessageLookupByLibrary.simpleMessage(
      "Введите пароль для sudo",
    ),
    "suspended": MessageLookupByLibrary.simpleMessage("Приостановлено…"),
    "switchKernelConfirmAndroid": m130,
    "switchKernelConfirmDesktop": m131,
    "switchKernelFailed": m132,
    "switchKernelSuccess": m133,
    "switchKernelTitle": MessageLookupByLibrary.simpleMessage("Смена ядра"),
    "switchProfile": MessageLookupByLibrary.simpleMessage("Сменить профиль"),
    "sync": MessageLookupByLibrary.simpleMessage("Синхронизация"),
    "system": MessageLookupByLibrary.simpleMessage("Система"),
    "systemApp": MessageLookupByLibrary.simpleMessage("Системные приложения"),
    "systemProxy": MessageLookupByLibrary.simpleMessage("Системный прокси"),
    "tab": MessageLookupByLibrary.simpleMessage("Вкладки"),
    "tabAnimation": MessageLookupByLibrary.simpleMessage("Анимация вкладок"),
    "tapToAuthorize": MessageLookupByLibrary.simpleMessage(
      "Нажмите, чтобы разрешить",
    ),
    "tcpConcurrent": MessageLookupByLibrary.simpleMessage("Параллельный TCP"),
    "testInterval": MessageLookupByLibrary.simpleMessage(
      "Интервал тестирования",
    ),
    "testUrl": MessageLookupByLibrary.simpleMessage("URL для теста"),
    "testWhenUsed": MessageLookupByLibrary.simpleMessage(
      "Тестировать при использовании",
    ),
    "textScale": MessageLookupByLibrary.simpleMessage("Масштаб текста"),
    "textScalePreview": MessageLookupByLibrary.simpleMessage(
      "Так будет выглядеть текст в приложении",
    ),
    "theme": MessageLookupByLibrary.simpleMessage("Тема"),
    "themeColor": MessageLookupByLibrary.simpleMessage("Цвет темы"),
    "themeDesc": MessageLookupByLibrary.simpleMessage(
      "Тёмный режим и настройка цветов",
    ),
    "themeMode": MessageLookupByLibrary.simpleMessage("Режим темы"),
    "tight": MessageLookupByLibrary.simpleMessage("Плотный"),
    "time": MessageLookupByLibrary.simpleMessage("Время"),
    "timeout": MessageLookupByLibrary.simpleMessage("Тайм-аут"),
    "tip": MessageLookupByLibrary.simpleMessage("Подсказка"),
    "toggle": MessageLookupByLibrary.simpleMessage("Переключить"),
    "tolerance": MessageLookupByLibrary.simpleMessage("Допуск"),
    "tonalSpotScheme": MessageLookupByLibrary.simpleMessage("Тональный акцент"),
    "tools": MessageLookupByLibrary.simpleMessage("Инструменты"),
    "torch": MessageLookupByLibrary.simpleMessage("Фонарик"),
    "total": MessageLookupByLibrary.simpleMessage("Всего"),
    "totalTraffic": MessageLookupByLibrary.simpleMessage("Общий трафик"),
    "tproxyPort": MessageLookupByLibrary.simpleMessage("Порт TProxy"),
    "trafficUsage": MessageLookupByLibrary.simpleMessage("Статистика трафика"),
    "transport": MessageLookupByLibrary.simpleMessage("Транспорт"),
    "tun": MessageLookupByLibrary.simpleMessage("TUN"),
    "tunAuthorizationFailed": MessageLookupByLibrary.simpleMessage(
      "Не удалось получить права для TUN, поэтому он выключен.",
    ),
    "tunDesc": MessageLookupByLibrary.simpleMessage(
      "TUN работает только в режиме администратора.",
    ),
    "tunVirtualAddress": MessageLookupByLibrary.simpleMessage(
      "Адрес виртуального адаптера",
    ),
    "turnOff": MessageLookupByLibrary.simpleMessage("Выключить"),
    "turnOn": MessageLookupByLibrary.simpleMessage("Включить"),
    "udpRelayMode": MessageLookupByLibrary.simpleMessage(
      "Режим ретрансляции UDP",
    ),
    "undo": MessageLookupByLibrary.simpleMessage("Отменить"),
    "unifiedDelay": MessageLookupByLibrary.simpleMessage("Единая задержка"),
    "unknown": MessageLookupByLibrary.simpleMessage("Неизвестно"),
    "unknownNetworkError": MessageLookupByLibrary.simpleMessage(
      "Неизвестная сетевая ошибка",
    ),
    "unmaximize": MessageLookupByLibrary.simpleMessage("Свернуть в окно"),
    "unnamed": MessageLookupByLibrary.simpleMessage("Без названия"),
    "unpinWindow": MessageLookupByLibrary.simpleMessage("Открепить окно"),
    "update": MessageLookupByLibrary.simpleMessage("Обновить"),
    "upload": MessageLookupByLibrary.simpleMessage("Отдача"),
    "uploadBandwidth": MessageLookupByLibrary.simpleMessage("Скорость отдачи"),
    "url": MessageLookupByLibrary.simpleMessage("URL"),
    "urlTip": m134,
    "useHosts": MessageLookupByLibrary.simpleMessage("Использовать hosts"),
    "useSystemHosts": MessageLookupByLibrary.simpleMessage(
      "Использовать системный hosts",
    ),
    "usedTraffic": MessageLookupByLibrary.simpleMessage(
      "Использованный трафик",
    ),
    "userAgent": MessageLookupByLibrary.simpleMessage("User-Agent"),
    "username": MessageLookupByLibrary.simpleMessage("Имя пользователя"),
    "value": MessageLookupByLibrary.simpleMessage("Значение"),
    "vibrantScheme": MessageLookupByLibrary.simpleMessage("Яркая"),
    "view": MessageLookupByLibrary.simpleMessage("Просмотр"),
    "virtualIpv4": MessageLookupByLibrary.simpleMessage("Виртуальный IPv4"),
    "vpnConfigChangeDetected": MessageLookupByLibrary.simpleMessage(
      "Обнаружено изменение настроек VPN",
    ),
    "vpnEnableDesc": MessageLookupByLibrary.simpleMessage(
      "VPN автоматически направляет весь системный трафик через VpnService.",
    ),
    "vpnTip": MessageLookupByLibrary.simpleMessage(
      "Изменения вступят в силу после перезапуска VPN",
    ),
    "webDAVConfiguration": MessageLookupByLibrary.simpleMessage(
      "Настройка WebDAV",
    ),
    "whitelistMode": MessageLookupByLibrary.simpleMessage(
      "Режим белого списка",
    ),
    "writeToSystem": MessageLookupByLibrary.simpleMessage(
      "Записывать в систему",
    ),
    "writeToSystemDesc": MessageLookupByLibrary.simpleMessage(
      "«Записывать в систему» также устанавливает системные часы; Android это игнорирует.",
    ),
    "yearsAgo": m135,
    "yearsAgoShort": m136,
    "yes": MessageLookupByLibrary.simpleMessage("Да"),
    "zhCN": MessageLookupByLibrary.simpleMessage("Упрощённый китайский"),
  };
}
