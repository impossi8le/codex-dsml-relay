# codex-dsml-relay

**Мост между Responses API (Codex) и Chat Completions (провайдеры) с лечением конкретного бага: DeepSeek V4 иногда печатает вызов инструмента текстовой разметкой `｜DSML｜` вместо структурированного `tool_calls`.**

[![PowerShell](https://img.shields.io/badge/launcher-PowerShell-5391fe)](#запуск)
[![Upstream](https://img.shields.io/badge/upstream-MetaFARS%2Fcodex--relay-6e5494)](https://github.com/MetaFARS/codex-relay)

> **Это не библиотека.** Здесь лежит рабочая обвязка вокруг [MetaFARS/codex-relay](https://github.com/MetaFARS/codex-relay):
> `.env`, скрипт запуска, проверенная конфигурация и разбор того, что реально ломается. Код моста — у upstream.

---

## Проблема

1. Codex Desktop умеет говорить **только** на OpenAI Responses API.
2. Провайдеры вроде DeepSeek отдают **Chat Completions**.
3. `codex-relay` переводит одно в другое.
4. Но у DeepSeek V4 есть баг: модель печатает вызов инструмента своей разметкой прямо в текст:

```
<｜DSML｜tool_calls>
  <｜DSML｜invoke name="shell">
```

Codex видит обычный текст, инструмент не вызывается — и ход молча зависает. Лечение — костыль
`dsml_heal` внутри моста: он срабатывает только когда аномалия действительно обнаружена и каждый
раз пишет в лог строку `quirk fired`.

## Схема

```
Codex Desktop
   → codex-relay  :4444    Responses ↔ Chat + лечение DSML
   → LiteLLM      :8001    алиасы моделей, сжатие контекста, логи
   → RouterAI / DeepSeek / Kimi
```

LiteLLM необязателен: в `.env` можно указать апстрим напрямую. Тогда теряются алиасы и сжатие
промптов, но мост работает.

## Запуск

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install codex-relay

copy .env.example .env     # вписать CODEX_RELAY_API_KEY
.\start.ps1                # обычный запуск
.\start.ps1 -Log           # с записью лога в logs/
```

`start.ps1` читает `.env` (построчно, с обрезкой кавычек), кладёт значения в переменные окружения
и запускает `codex-relay.exe`. Параметры после `--` передаются мосту как есть.

## Подключение Codex

Одна строка в `%USERPROFILE%\.codex\config.toml` — порт провайдера:

```toml
[model_providers.litellm]
base_url = "http://127.0.0.1:4444/v1"
```

Остальное (`wire_api = "responses"`, `env_key`, имя модели) не меняется. Мост умеет печатать
готовый фрагмент конфига вместе с каталогом моделей:

```powershell
.\.venv\Scripts\codex-relay.exe --print-config --model-catalog models.json
```

## Как проверить, что лечение работает

Ищите в логе строку `quirk fired` с именем `dsml_heal`:

| В логе | В чате | Вывод |
|---|---|---|
| `quirk fired` есть | разметки нет | лечение сработало |
| `quirk fired` есть | разметка видна | утечку распознали, но не разобрали |
| строки нет | — | утечки не было |

Отключить, когда баг починят на стороне провайдера:

```
CODEX_RELAY_DISABLE_QUIRKS=dsml_heal
```

## Что выяснилось на практике (29.10.2026)

Утечка воспроизводится **стабильно**, но только когда Codex реально вызывает инструмент. Запросы
вида «скажи слово» проходят чисто и создают ложное впечатление, что всё в порядке.

| Алиас в LiteLLM | Реальная модель | Поведение |
|---|---|---|
| `claude-3-5-haiku-20251011` | deepseek-v4.1-flash | утечка DSML, 5 из 5 |
| `claude-3-opus-20240229` | deepseek-v4-pro | утечка DSML |
| `claude-3-5-haiku-20241022` | deepseek-v4-flash | `tools[0].type is invalid or missing` |
| `claude-3-5-sonnet-20241022` | kimi-k3 | утечки нет, но инструмент не вызывается |

**Важная находка:** в одном из вариантов маркер приходит повреждённым, и `dsml_heal` его не
узнаёт — в логе нет `quirk fired`:

```
<｜｜DSML｜｜ calls>      ← приходит так (U+FF5C дважды, слово "calls")
<｜DSML｜tool_calls>     ← ожидается так
```

Байты: `3c ef bd 9c ef bd 9c 44 53 4d 4c ef bd 9c ef bd 9c 20 63 61 6c 6c 73 3e`.
Костыль написан под каноническую форму — этот вариант стоит сообщить автору upstream.

## Обязательная настройка при работе через LiteLLM

```
CODEX_RELAY_DROP_PARAMS=["stream_options"]
```

Без неё каждый запрос падает с `unsupported_stream_choices: upstream sent choice data after
finish_reason`: LiteLLM с `include_usage` присылает после чанка с `finish_reason` ещё один, у
которого непустой `choices`. Мост считает это нарушением протокола. Проверено на LiteLLM 1.106.0.

## Настройки

Все параметры — в `.env` (шаблон `.env.example`).

| Переменная | По умолчанию | Смысл |
|---|---|---|
| `CODEX_RELAY_UPSTREAM` | openrouter | базовый URL апстрима (Chat Completions) |
| `CODEX_RELAY_API_KEY` | — | ключ, подставляемый в запросы к апстриму |
| `CODEX_RELAY_PORT` | 4444 | порт прослушивания |
| `CODEX_RELAY_BIND` | 127.0.0.1 | адрес прослушивания |
| `CODEX_RELAY_MODEL_MAP` | — | переименование моделей `источник:цель` |
| `CODEX_RELAY_DROP_PARAMS` | — | какие параметры не отправлять наверх |
| `CODEX_RELAY_DISABLE_QUIRKS` | — | отключить конкретное лечение |

## Откат

Вернуть в `config.toml` порт `:8001`. Мост можно оставить запущенным — он не мешает.

## Лицензия

MIT — см. [LICENSE](LICENSE). Права на upstream-код принадлежат авторам
[MetaFARS/codex-relay](https://github.com/MetaFARS/codex-relay).
