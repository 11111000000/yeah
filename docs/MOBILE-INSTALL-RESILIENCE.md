# Yeah Mobile: устойчивость установки — план «сейчас / перед v0.72»

Дата: 2026-12-29. Основано на проверке артефакта v0.71, тулчейна,
install-gate и официальных доков Android 16/17. Ответ владельцу —
в тексте сессии; этот файл — чек-лист для следующей волны.

## Проверенные факты (не предположения)

- Прямая ссылка релиза v0.71 отдаёт **94 370 955 Б**,
  sha256 `8554725c8c90607fc1c5ceb7ed8386e9be651d120c16dd6f395f2e1da9b32721`
  — совпадает с локальным `artifacts/yeah-mobile-v0.71-arm64.apk`,
  digest ассета GitHub и sha256 на сайте. **Серверная порча исключена.**
- v0.71 проходит весь `check-install-readiness.py`: подписи v2+v3,
  25/25 библиотек `p_align>=16384`, 8/8 `exported`,
  minSdk=22 targetSdk=36, versionCode=71. Доп. проверено вручную:
  `resources.arsc` stored+4-aligned, `extractNativeLibs=true`, нет zip64,
  нет `sharedUserId`, только `lib/arm64-v8a`.
- **Тулчейн-противоречие:** `android-14` = build-tools **34.0.0**,
  `zipalign` БЕЗ `-P`; `android-15` = **35.0.0**, с `-P <pagesize_kb>`.
  `build-yeah-mobile.sh` зовёт `"$BT/zipalign" -f -P 16 4 …` безусловно;
  `BT = YEAH_MOBILE_BUILD_TOOLS || SDK_BUILD_TOOLS || ~/android-toolchain/android-14`.
  `flake.nix` пинит `buildToolsVersions = ["34.0.0"]` →
  `SDK_BUILD_TOOLS=…/34.0.0`. **Документированная команда
  `nix develop -c ./scripts/build-yeah-mobile.sh` на свежем окружении
  падает на zipalign** (34 не знает `-P`). Рабочие сборки ехали на 35.0.0.
  В nix store build-tools вообще не реализованы.
- **Пробелы gate:** вызов без `--previous-apk` (опция есть, не используется)
  → рост versionCode между релизами не проверяется; проверки непрерывности
  сертификата нет; не проверяются arsc/extractNativeLibs/zip64/ABI.
  Реальной установки+запуска (смоук) нет — только статика.
- **Стенд:** на хосте нет `/dev/kvm`, 4 ядра / 7 GB → быстрый эмулятор
  невозможен (TCG — десятки минут на загрузку). `adb devices` пусто.
- **Сайт:** `site/mobile/index.html:211` всё ещё обещает
  «Install over any previous build: the session data and the agent key
  survive» — **ложь для ≤v0.69 → v0.70+** (ротация ключа в v0.70,
  commit `c70e2f22`). Вероятная причина отказов у Chuk/Artsiom.
- Android 16/17 (офиц. доки): блокировок установки для targetSdk 36 нет;
  16 KB — runtime, не install. Developer verification — только
  сертифицированные устройства, BR/ID/SG/TH с 30.09.2026, глобально 2027+;
  кастомные ROM (LineageOS/GrapheneOS//e/OS) не затронуты; adb/advanced
  flow исключены. **Не причина у текущих репортёров**, но будущий риск
  для приватного sideload на стоковых устройствах.

## Гипотезы по репортёрам (ранжировано)

- **Artsiom (GrapheneOS, v0.69):** конфликт подписи/versionCode
  (все ≤v0.69 имели code 30) при обновлении; либо 16 KB-крах при ЗАПУСКЕ
  (v0.69 до фикса loader/exec1), принятый за отказ установки; иначе
  обрезанная загрузка.
- **Chuk (LineageOS 16 fail / /e/OS 16 ok):** на LineageOS-телефоне
  вероятно стояла ≤v0.69 → signature mismatch с v0.71; либо целостность
  загрузки. Сама ROM вряд ли (обе AOSP).
- **Ilya (Android 17, чистая установка):** обрезанная загрузка;
  x86_64-эмулятор (APK только arm64 → `NO_MATCHING_ABIS`);
  unknown-sources / advanced protection; место на диске.

## СЕЙЧАС (без новой сборки), по убыванию пользы

1. **Починить quick-start сайта** (`site/mobile/index.html`):
   шаг 2 → «поверх v0.70+ — обычное обновление; поверх ≤v0.69 —
   сначала удалить (ключ ротирован в v0.70), сессии/ключ не переносятся;
   настройки спасает «Резервная копия»». Явно вынести «только arm64»
   и «сверь sha256/размер». Убирает самый вероятный массовый отказ.
2. **Собрать точные данные у репортёров** (шаблон):
   текст ошибки установщика ИЛИ вывод `adb install -r`;
   sha256 скачанного файла; модель/ROM/билд Android;
   `getconf PAGE_SIZE`; `adb shell getprop ro.product.cpu.abilist`;
   стояла ли старая yeah/Emacs и какая. Без кода `INSTALL_FAILED_*` — гадание.
3. **Путь диагностики для репортёров:** `adb install` даёт точный код
   (SIGNATURE / VERSION_DOWNGRADE / NO_MATCHING_ABIS /
   DEPRECATED_SDK_VERSION / INSUFFICIENT_STORAGE). Без adb — сверить
   sha256+размер, проверить unknown-sources/advanced protection, место.
4. **Разовый эмулятор-тест (дорого, опционально):** x86_64 Android 16
   с ARM-трансляцией ставит arm64 APK; без KVM загрузка десятки минут —
   только разовая проверка, не гейт. Предпочтительнее реальный телефон
   по adb или удалённый хост с KVM/ARM.

## ДО v0.72 (в yeah-mobile, волнами)

- **A. Воспроизводимость (обязательно):** поднять `flake.nix`
  `buildToolsVersions` до 35.0.0/36.0.0 и fallback скрипта
  `android-14`→`android-15`; проверить, что `nix develop -c …` собирает
  APK, проходящий gate. Команда из release notes должна быть правдой.
- **B. Усилить install-gate (обязательно):** звать с `--previous-apk`
  (рост versionCode); **непрерывность сертификата** (отпечаток ==
  предыдущему релизу — ловит случайную ротацию/потерю ключа);
  `resources.arsc` stored+4-aligned; `extractNativeLibs` согласован;
  нет zip64; есть `lib/arm64-v8a`; осмысленный versionName.
- **C. Смоук установки+запуска** на эмуляторе/устройстве (Android 16,
  4 KB и 16 KB; чистая и поверх предыдущей) в release-gate. Статика не
  ловит runtime-крах. Начать с одного реального устройства по adb.
- **D. Ключ:** офлайн/age резервная копия keystore вне git; процедура
  ротации задокументирована; gate непрерывности (B) страхует. Сейчас
  `keystore/yeah-mobile.keystore` + `.pass` — единственная копия;
  потеря = ещё одна ротация = осиротевшие установки.
- **E. Android 17-готовность (до bump targetSdk 37):** аудит static-final
  reflection в Java-порту/агенте (`IllegalAccessException`); SMS OTP
  (агент не читает — ок); CT по умолчанию (GnuTLS/curl); background audio.
  Developer verification: задокументировать «advanced flow»/adb на сайте
  для стоковых устройств; решить, регистрироваться ли verified developer
  (**решение владельца**).
- **F. Дистрибуция:** ассет `.sha256` (+размер) рядом с APK; на сайте —
  кнопка копирования sha256; явно «arm64 only». Для x86_64-эмуляторов —
  arm64-образ либо отдельная x86_64-сборка (**решение владельца**, +размер).

## Приоритет

Сейчас: **1 (сайт) + 2 (данные репортёров)** — максимум сигнала за минимум
усилий. Перед v0.72: **A + B обязательны**, C/D/E/F по готовности.
Структурных дефектов v0.71 не найдено: следующая версия чинит не APK,
а обвязку (воспроизводимость, gate, ключ) и собирает точные отказы.

## Сделано (2026-12-29, три микро-прогона; коммиты локальные, не запушены)

- **1 (сайт):** quick-start починен — yeah `145ca0a`: поверх ≤v0.69
  сначала удалить (ключ ротирован в v0.70), «только arm64», sha256+размер.
- **A (воспроизводимость):** yeah-mobile `91136bf4` — flake
  buildToolsVersions 35.0.0, fallback android-15; `4c2d9e29` —
  libexec-пути flake; `nix develop` проверен: JAR/ZA/ZA-P/CC/NDK/
  SIGNER/AAPT OK. Команда из release notes снова правда.
- **B (gate):** `ddb93e5d` — `check-install-readiness.py` (v2-сертификат
  прямо из Signing Block без java; arsc stored+4-aligned; lib/arm64-v8a;
  нет zip64; extractNativeLibs; 16 KB; exported; versionCode) +
  `break-install-readiness-control.py` (4 мутации). `4f916919` —
  `publish-release.sh` гоняет gate с `--previous-apk scripts/current.apk`
  до тега/аплоада; ротация только `YEAH_MOBILE_CERT_ROTATION=1` +
  uninstall-first предупреждение в notes; sha256-ассет. Негатив
  показан: republish v0.71 отказан на fake gh.
- **Claim:** `install-gate-continuity` **holds** (pass, control_reach
  subject, fresh-context) — `98721621` + `docs/adr/0001`. Попутно
  закрыта дыра самого контроля: zip-rewrite strips Signing Block,
  сигнатурные проверки отказывают любому переписанному APK, и loose
  substring bite-тесты маскировали отключённую проверку; теперь каждый
  bite требует FAIL конкретной проверки (intact rc=0, sed-broken rc=1).
- **C (смоук, заготовка):** `59f691c8` — `scripts/smoke-install.sh`
  (install -r / --clean, запуск, процесс жив, logcat FATAL; честно
  отказывает rc=2 без устройства — проверено) +
  `docs/INSTALL-REPORT-TEMPLATE.md` для репортёров. Позитивный путь
  требует реального телефона: на хосте нет устройств и /dev/kvm.
- **D (ключ):** локальный бэкап
  `~/backups/yeah-mobile-keystore-2026-12-29.tar.gz` (chmod 600, состав
  проверен, sha256 `74d1204f…caa3cdd`). **Офлайн-копия вне хоста —
  действие владельца.**
- **E (reflection-скан):** `grep setAccessible/getDeclared*` по
  `build/emacs/java` — один файл, `EmacsNoninteractive.java`
  (createAppContext, createPackageContext, LoadedApk.getClassLoader —
  hidden-API в noninteractive-пути). Риск Android 17 noted; чинить
  до bump targetSdk 37, не сейчас.

**Открыто / владельцу:** claim `the-payload-update-verifies-content`
**refuted** (`scripts/check-update.sh`) — противоречие spec, молча не
чинилось; точные отказы репортёров не собраны (шаблон готов); диск 91%
(9.6 GB свободно); все коммиты обоих репо не запушены (пуш по спросу).