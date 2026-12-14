# ShenWall

ShenWall — приложение на SwiftUI для импорта и организации архивов обоев `.tendies` и ZIP на iOS. Исходники находятся в `ShenWall/`; первоначальный `ShenWall-hotdog.zip` сохранён для справки и при сборке не используется.

## Возможности

- Библиотека импортированных файлов с выбором и удалением; файлы сохраняются в Documents. Удаление из библиотеки **не** удаляет системные обои.
- Красно-графитовый интерфейс, экраны диагностики движка, настроек и журнала. Журнал можно скопировать или очистить; сохранение между запусками по умолчанию выключено. Журнал может содержать пути и сведения об устройстве — проверяйте его перед отправкой.
- Интерфейс на английском, русском, немецком, испанском и упрощённом китайском. Тактильный отклик и подсказку после копирования можно отключить.
- Отдельная библиотека `.passthm`/`.pastthm`/`.passtheme` импортирует архивы, проверяет и показывает локальное превью цифровых клавиш. Экспериментальные Apply/Restore используют отдельный hotd0g/VoiceShortcuts backend: пишут только в уже существующие каталоги `TelephonyUI-8`, `-9` и `-10`, где тема содержит полный набор цифр, и сохраняют исходные файлы в Application Support перед записью. После записи выполняется проверка чтением; активация темы и обновление кэша iOS не подтверждаются.
- Экспериментальное подключение к VoiceShortcuts через hotd0g. Импорт выполняет координируемое копирование выбранного файла с security-scoped доступом и проверяет центральный каталог ZIP, CRC и структуру поддерживаемого дескриптора до сохранения. Дубликаты по содержимому отклоняются, разные файлы с одинаковым именем сохраняются отдельно. Поддерживаются ZIP с методами Store и Deflate, в том числе записи с data descriptor; ZIP64, зашифрованные архивы, симлинки и небезопасные пути отклоняются. Полные дампы с базами и configurations не поддерживаются.
- Новые дескрипторы копируются в обнаруженный раздел PosterBoard. Затем приложение пытается удалить только те старые дескрипторы, которые записаны в его собственном журнале установок. Системные и чужие обои намеренно не удаляются. Дескрипторы из более старых версий ShenWall без журнала не распознаются; при переустановке приложения журнал также может быть потерян.
- Для выбора одного файла используется системный `UIDocumentPickerViewController` в режиме копирования. Размер показывается для сохранённого файла; если внутри архива есть подходящее изображение с именем preview, thumbnail или cover, создаётся уменьшенная миниатюра.
- Доступны два экспериментальных способа работы с PosterBoard: Class-7/App Group и legacy hotd0g/VoiceShortcuts. Движок выбирается только вручную в настройках; автоматического выбора и переключения между маршрутами нет. Для Class-7 требуется разрешённая App Group entitlement; legacy-маршрут требует работающего VoiceShortcuts XPC и доступа к хранилищу. Доступ к хранилищу не подтверждает совместимость конкретного устройства или активацию обоев. Экран движка ничего не проверяет, пока пользователь не выберет маршрут и не нажмёт кнопку подключения.
- Кнопка «Открыть PosterBoard» отправляет запрос через частный интерфейс iOS и может не сработать. В таком случае откройте галерею вручную с экрана блокировки.

## Ограничения и безопасность

Код установки обоев и passcode-тем **экспериментальный и не проверен на устройстве**. Подключение к движку не гарантирует доступа, правильной установки или отображения обоев. Копирование не подтверждает, что обои появились в галерее или стали активными. Passcode Apply не подтверждает, что iOS прочитала новый кэш или отобразила клавиши. Предыдущие записанные ShenWall дескрипторы удаляются после копирования и сохранения журнала, **до подтверждения отображения**; автоматического восстановления старых обоев нет. Если удаление не удалось, приложение сообщает об этом и сохраняет запись для повторной попытки. При аварийном завершении во время копирования могут остаться неучтённые файлы. Сделайте резервную копию и используйте тестовое устройство.

Passcode Apply поддерживает только точные каталоги `TelephonyUI-8`, `TelephonyUI-9` и `TelephonyUI-10`, найденные в архиве; неполный набор для варианта пропускается. До первой записи приложение сохраняет оригиналы и контрольные суммы в собственном Application Support, проверяет каждую запись обратным чтением и запрещает повторное применение до Restore. Restore не перезаписывает файлы, которые после установки были изменены другим процессом; при конфликте он оставляет их нетронутыми и сохраняет резервную копию. Эти резервные копии удаляются вместе с приложением, поэтому до Restore нельзя удалять ShenWall или очищать её данные. Доступ через hotd0g и путь TelephonyUI не проверены на реальном устройстве; отказ доступа завершает операцию без записи, но авария устройства/ОС может помешать автоматическому откату.

Nime ([X1whey/Nime](https://github.com/X1whey/Nime)) послужил ориентиром для структуры экранов и функций диагностики. Идеи разбора ZIP по центральному каталогу и маршрутизации `video-descriptors` взяты из [KAMUI](https://github.com/murk-sus/kamui-escape) (MIT, исходная лицензия: `ThirdParty/KAMUI-LICENSE.txt`). Дескрипторы `video-descriptors` направляются в Photos, а явно указанный `com.apple.Posters.CollectionsPosterApp` — в соответствующий существующий раздел. Разделы автоматически не создаются и обои в них не дублируются. ShenWall экспериментально использует Class-7/App Group при наличии разрешённой группы и пытается запросить обновление PosterBoard; очистка всей системной галереи не выполняется. Не все варианты `.tendies` поддерживаются; ручная проверка на конкретной версии iOS обязательна.

Компонент `Hotd0gShim` содержит уведомление об авторском праве и лицензии GPL-3.0-or-later; перед распространением проверьте применимые лицензионные требования.

## Сборка

Нужны macOS и Xcode с установленным iOS SDK. При запуске на iOS 26+ используются системные `glassEffect`, `GlassEffectContainer` и стеклянные стили кнопок; iOS 15–25 получают системный material-fallback. Максимальная версия SDK для Codemagic ограничена iOS 27.3 Release Candidate. Откройте `ShenWall.xcodeproj` и выберите общую схему `ShenWall`. Целевая версия — iOS 15.0 и новее; для установки на устройство потребуется настроить подпись и команду разработчика в Xcode.

Проверка сборки без подписи из корня репозитория:

```sh
xcodebuild -project ShenWall.xcodeproj -scheme ShenWall \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

GitHub Actions (`.github/workflows/build-ipa.yml`, при отправке изменений и вручную) и Codemagic проверяют установщик во временных каталогах и собирают неподписанный IPA, ZIP с IPA и отдельный `ShenWall-project.zip` с исходным проектом. CI также запускает тесты импорта и транзакций Apply/Restore passcode-тем на временных каталогах с подменённым backend; они не обращаются к системным кэшам устройства. Создать архив исходников отдельно можно командой `python3 scripts/package-source.py`. IPA можно передать совместимому инструменту подписи; приложение не требует заранее заданной команды, сертификата или App Group entitlement. При сборке в Xcode выберите свою команду и при необходимости измените Bundle Identifier: `Info.plist` использует значение из настроек сборки. Для ручной подписи настройте профиль и сертификат в Xcode или передайте совместимые настройки своему инструменту.

### Подпись неподписанного IPA

Сборка не включает заранее выбранную команду разработчика, App Group или provisioning-профиль. CI создаёт именно `ShenWall-unsigned.ipa` для последующей подписи и проверяет наличие ARM64, Bundle ID, исполняемого файла, отсутствие `_CodeSignature` и встроенного `embedded.mobileprovision`. Проверка структуры **не проверяет и не гарантирует** пригодность сертификата, профиля или конкретного инструмента. Подписывайте IPA только доверенным инструментом и не передавайте никому свой сертификат, пароль или ключ.

1. Скачайте **ShenWall-build** из успешного запуска GitHub Actions и распакуйте `ShenWall-unsigned.ipa` (внутри артефакта также есть ZIP с тем же IPA и архив проекта).
2. При необходимости укажите Bundle ID, разрешённый вашим профилем. При ручном запуске GitHub Actions введите его в поле `bundle_id`; для Codemagic задайте переменную `SHENWALL_BUNDLE_ID`. Без неё используется `com.shenwall.app`. Ручной запуск GitHub workflow доступен, когда файл workflow есть в ветке по умолчанию; автоматическая сборка запускается при push.
3. Подпишите и установите IPA выбранным совместимым способом, следуя инструкциям этого инструмента. Сертификат и профиль должны подходить друг другу, Bundle ID и устройству; для некоторых способов нужны дополнительные условия на версии iOS.

Для локальной unsigned-сборки с выбранным идентификатором добавьте к команде `xcodebuild` параметр `PRODUCT_BUNDLE_IDENTIFIER=com.example.shenwall`. Для проверки **неподписанного** IPA после сборки можно выполнить:

```sh
python3 scripts/validate_ipa.py ipa ShenWall-unsigned.ipa --bundle-id com.example.shenwall
```

Не запускайте эту проверку на уже подписанном IPA: она специально отклоняет встроенный профиль и каталог подписи. Некоторые способы установки могут сами изменить Bundle ID и добавить разрешённые права при подписи; не удаляйте их после подписания.

Универсальная совместимость с **любым** сертификатом или методом невозможна: iOS проверяет действительность подписи, профиль, устройство и права. Возможность установить IPA не гарантирует, что частный LaunchServices или доступ hotd0g будут работать. Сборка и поведение приложения ещё требуют проверки на macOS и конкретном устройстве.

## Структура

- `ShenWall/` — SwiftUI-интерфейс, библиотека, Objective-C-компонент и локализации.
- `ShenWall.xcodeproj/` — проект и общая схема Xcode; файл проекта восстановлен, поскольку исходный файл в архиве был обрезан.
- `.github/workflows/build-ipa.yml` и `codemagic.yaml` — конфигурация сборки.

Тест установщика на macOS (не обращается к системным обоям):

```sh
swiftc ShenWall/WallpaperInstaller.swift Tests/WallpaperInstaller/main.swift -o /tmp/shenwall-tests
/tmp/shenwall-tests
```

Тест ZIP-распаковщика на macOS:

```sh
python3 Tests/TendiesZip/create_fixtures.py /tmp/shenwall-zip-fixtures
swiftc ShenWall/TendiesZipExtractor.swift Tests/TendiesZip/main.swift -o /tmp/shenwall-zip-tests
/tmp/shenwall-zip-tests /tmp/shenwall-zip-fixtures
```


### Проверка импорта и выбора движка

```sh
python3 Tests/TendiesZip/create_fixtures.py /tmp/shenwall-zip-fixtures
swiftc ShenWall/TendiesZipExtractor.swift ShenWall/WallpaperImport.swift Tests/WallpaperImport/main.swift -o /tmp/shenwall-import-tests
/tmp/shenwall-import-tests /tmp/shenwall-zip-fixtures
swiftc ShenWall/EngineManager.swift Tests/EngineManager/main.swift -o /tmp/shenwall-engine-tests
/tmp/shenwall-engine-tests
```

Эти тесты используют временные локальные файлы на macOS. Отдельная задача `picker-ui-test` в GitHub Actions запускает XCTest на доступном симуляторе iPhone: проверяет открытие/отмену системного выбора и повторное открытие, выбор синтетического архива из отдельного локального каталога Files, импорт и наличие файла после перезапуска приложения. Тестовый каталог предоставляется отдельной копией приложения с изменённым идентификатором только в симуляторе; проверяемое приложение и его настройки не меняются. Конкретная версия симулятора видна в аннотациях запуска CI.

Тесты **не** проверяют iCloud, сторонние File Provider, реальные обои или установку на физическом устройстве. Успех симулятора не устанавливает причину непоказа окна на конкретном iPhone и не подтверждает работу движка на какой-либо версии iOS. Реальная совместимость частных механизмов зависит от устройства, версии iOS и подписи.

### Experimental Class-7 access (iOS 27.2)

The Nime/KAMUI-derived Class-7 route searches for the live PosterBoard container using an App Group already present in the **signed** app. It temporarily moves that group's `Library/Caches` and replaces it with a symlink while the private access token is held, then restores it. This is an unsupported private mechanism, not a guarantee of compatibility; interruption or other apps concurrently using the same group may affect group caches. Back up the device first. It never deletes unrecorded wallpaper descriptors. The previous ShenWall descriptor may be removed before visual activation is confirmed.

The default project and unsigned IPA **do not add an App Group or change signing**. For Class-7, the signing profile must authorize an App Group, the signed app must contain that entitlement, and the signing tool must preserve it. A personal certificate alone does not establish that. Configure an authorized group with your signing tool or Xcode; do not copy another developer's group ID unless your profile authorizes it. The Class-7 path will not be available if the entitlement is absent. ESign/profile behavior and real-device operation of this ShenWall adaptation have not been verified here.

The access implementation is adapted from Nime/KAMUI; see `ThirdParty/KAMUI-NIME-NOTICE.txt`. Class-7 attempts the existing signed group without changing Bundle ID or entitlements. The import picker now uses Nime's single-file, local-copy configuration; validation and library storage remain ShenWall's implementation.
