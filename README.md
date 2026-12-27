# CHDV CLI для iOS (нативный SwiftUI)

Нативное приложение iOS (SwiftUI, без WebView и сторонних зависимостей) к API `chdv-cli` (`kap-server` REST + WebSocket) на ноутбуке владельца. В сети ноутбука или снаружи через `https://cli.cherfam.ru`.

- Bundle ID: `com.inv.gen` (использует слот приложения `Online` в sideloop — подписывается вместо него, не создавая 4-го приложения на бесплатном Apple ID).
- Иконка: ChDV Brand v2, проект `chdvcli` (знак `© ChDV`).
- Сборка: GitHub Actions (`macos-latest`, XcodeGen → `xcodebuild` unsigned `.ipa`), подпись и установка: sideloop на ноутбуке.

## Возможности (MVP 1.0.0)
- Вход через форму входа `chdv-gate` (`admin` + пароль, cookie `chdv_gate` 30 дней); пароль и cookie хранятся в iOS Keychain.
- Нативная разблокировка Face ID / кодом устройства (`LocalAuthentication`), автоблокировка при уходе в фон (настраивается в «Настройках»).
- Список сессий (с индикатором работы и ожидающего ответа), новая сессия, архивирование свайпом, pull-to-refresh.
- Чат с живым потоком по WebSocket `/api/v1/ws`: переподключение, ответ `pong` на `ping`, пузыри пользователя, Markdown с блоками кода и кнопкой «Копировать», сворачиваемые размышления и вызовы инструментов, стоп генерации (`prompts/{id}:abort`).
- Карточки подтверждения команд («Разрешить», «Разрешить для всей сессии», «Отклонить») и вопросов агента (одиночный/множественный выбор, свой вариант, пропуск) через `/interactions`.
- Выбор модели из доступных по API-ключам (`AIShop`, `AIdost`…); вход Moonshot OAuth в приложении не используется.

## Как собрано
`.github/workflows/ios.yml` → артефакт `chdvcli-unsigned.ipa` → sideloop `/api/ipa` → `/api/ipa/use` → `/api/refresh` (`app=com.inv.gen`).

Пароль приложения (`chdv-gate`) и Apple ID в репозитории и коде не хранятся.

Разработчик: ChDV. © ChDV
