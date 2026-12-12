# CodeCompanion в Neovim

`codecompanion.nvim` (v20) подключён через встроенный `vim.pack` (вместе с
`plenary.nvim`) и настроен как быстрый кодовый сопроцессор поверх любых
OpenAI-совместимых эндпоинтов: локальных (`Strata`, `llama-server`, `vLLM`,
`Ollama`) и облачных/корпоративных шлюзов. Каждый профиль сам объявляет тип
адаптера (`adapter`): по умолчанию `openai-compatible`, а `deepseek` включает
нативный адаптер DeepSeek (reasoning/thinking и `reasoning_content`).

Модуль конфигурации: `nvim/lua/plugins/codecompanion.lua`. Системный парсер
`tree-sitter-yaml` ставится из `install/packages/base.txt` и подгружается в
`nvim/lua/treesitter.lua`, поэтому встроенные промпты и `:checkhealth
codecompanion` работают нативно без плагина `nvim-treesitter`.

## Где живут профили и токены

Репозиторий остаётся read-only: при обычном запуске Neovim ничего на диск не
пишет и читает несекретный шаблон из репозитория. Пользовательский файл
создаётся в `~/.local/share` только при первом сохранении/редактировании
профилей (с правами `0600`):

| что | путь | в git |
|---|---|---|
| шаблон по умолчанию | `nvim/codecompanion.default.json` | да |
| локальные профили, токены и выбранная модель | `~/.local/share/nvim/codecompanion/profiles.json` | нет (`0600`) |
| переопределение пути (для тестов/изоляции) | `$CODECOMPANION_PROFILES_FILE` | нет |

Если `~/.local/share/nvim/codecompanion/profiles.json` ещё не существует,
команды `<leader>ae`, `<leader>aE` и `<leader>am` автоматически заполняют его
копией `nvim/codecompanion.default.json`. При сохранении этого файла в Neovim
(`:w`) автокоманда `BufWritePost` сразу перечитывает профили и обновляет
активные адаптеры без перезапуска редактора.

## Переключение рабочей модели и настройка эндпоинта

### Горячие клавиши и команды управления

| клавиши / команда | режим | действие |
|---|---|---|
| `<leader>am` / `:CodeCompanionModel` | `n` | Открыть пикер `fzf-lua`: выбрать профиль, затем модель (подтягивает живой список с `${base_url}/v1/models`, кэш 5 мин, либо статический список из JSON). В том же меню можно ввести произвольный ID модели вручную или принудительно обновить `/v1/models`. |
| `:CodeCompanionModel <профиль> [модель]` | cmdline | Мгновенно переключить профиль и модель с `<Tab>`-автодополнением (например, `:CodeCompanionModel strata Qwen4-35B-A3B`). |
| `:CodeCompanionModel status` | cmdline | Показать текущий активный профиль, модель и `base_url`. |
| `:CodeCompanionModel refresh` | cmdline | Сбросить кэш `/v1/models` и открыть выбор модели заново. |
| `<leader>aE` / `:CodeCompanionEndpoint` | `n` | Пошаговый мастер настройки эндпоинта (`profile`, `adapter`, `base_url`, `token`, `model`) либо переход к редактированию JSON. |
| `<leader>ae` / `:CodeCompanionEndpoint edit` | `n` | Открыть `~/.local/share/nvim/codecompanion/profiles.json` в буфере (при первом вызове создаёт файл из шаблона). |
| `ga` | буфер чата / окно inline | Штатный выбор адаптера и модели внутри открытого окна CodeCompanion. |

Переключение через `<leader>am` или `:CodeCompanionModel` меняет модель сразу
во всех режимах (`chat`, `inline`, `cmd`, `background`), синхронизирует уже
открытые буферы чата и сохраняет выбор в `profiles.json`.

### Формат `profiles.json`

```json
{
  "active": {
    "profile": "strata",
    "model": "Qwen4-35B-A3B"
  },
  "profiles": {
    "strata": {
      "label": "Strata",
      "adapter": "openai-compatible",
      "base_url": "http://127.0.0.1:8080",
      "token": "",
      "model": "Qwen4-35B-A3B",
      "models": [
        "Qwen4-35B-A3B",
        "Qwen3.8-Flash-Next"
      ],
      "temperature": 0.2,
      "reasoning_effort": "low"
    },
    "work_gateway": {
      "label": "Work Gateway",
      "adapter": "openai-compatible",
      "base_url": "https://llm.internal.example/v1",
      "token": "cmd:secret-tool lookup service work-llm",
      "model": "qwen3-coder-30b",
      "temperature": 0.1,
      "extra_body": {
        "top_p": 0.95
      }
    },
    "deepseek": {
      "label": "DeepSeek",
      "adapter": "deepseek",
      "base_url": "https://api.deepseek.com",
      "token": "DEEPSEEK_API_KEY",
      "model": "deepseek-v4-flash",
      "models": [
        "deepseek-v4-flash",
        "deepseek-v4-pro"
      ]
    }
  }
}
```

Правила обработки полей:

- **`adapter`**: тип базового адаптера CodeCompanion. `"openai-compatible"`
  (значение по умолчанию, если поле отсутствует) покрывает локальные серверы и
  любые OpenAI-совместимые шлюзы. `"deepseek"` включает нативный адаптер
  DeepSeek: `base_url` по умолчанию `https://api.deepseek.com`, пути
  `/chat/completions` и `/models` (без `/v1`), поддержка `thinking` и
  `reasoning_effort` со значениями `high`/`max`. Для прямого доступа к DeepSeek
  укажи `"token": "DEEPSEEK_API_KEY"` (или `cmd:`/`file:`/литерал).
- **`base_url`**: можно указывать как `http://127.0.0.1:8080`, так и
  `http://127.0.0.1:8080/v1` (завершающий `/v1` убирается автоматически), чтобы запросы не дублировали путь `/v1/v1/chat/completions`. Если у шлюза
  нестандартные пути, задай `chat_url` (по умолчанию `/v1/chat/completions`, а для `adapter: deepseek`
  — `/chat/completions`) и `models_endpoint` (по умолчанию `/v1/models`, для
  DeepSeek — `/models`).
- **`token`** поддерживает несколько форматов:
  - `""` (пустая строка): для локальных `Strata` / `llama-server` заголовок
    `Authorization` вообще не отправляется (и не подхватывает чужой
    `OPENAI_API_KEY` из окружения).
  - `ИМЯ_ПЕРЕМЕННОЙ` (заглавные латинские буквы, цифры и `_`, например
    `OPENAI_API_KEY` или `OPENROUTER_API_KEY`): читается из окружения процесса.
  - `cmd:<команда>`: берёт stdout команды, удобно хранить ключ в `gnome-keyring`
    через `secret-tool`:
    ```sh
    secret-tool store --label="OpenRouter API" service openrouter
    ```
    и прописать `"token": "cmd:secret-tool lookup service openrouter"`.
  - `file:<путь>`: читает токен из файла (например, `file:~/.secrets/llm.key`).
  - любая другая строка трактуется как литеральный Bearer-токен (сам
    `profiles.json` создаётся с правами `0600`).
- **`temperature`** и **`reasoning_effort`** пробрасываются в параметры
  запроса. Для OpenAI-совместимых профилей доступны `"off"`, `"low"`,
  `"medium"`, `"high"`; для `adapter: deepseek` — `"high"` и `"max"`
  (неподдерживаемое значение игнорируется, и DeepSeek использует `max`). Для
  быстрых правок кода и генерации тестов на гибридных/MoE-моделях (вроде
  `Qwen4-35B-A3B` в Strata) держи `reasoning_effort = "low"` и
  `temperature = 0.2`.
- **`extra_body`**: произвольный JSON-объект с дополнительными полями тела
  запроса под специфичные движки (`top_k`, `repetition_penalty`, `chat_template_kwargs` и т.п.).

## Клавиши и ежедневные сценарии

Все привязки собраны под префиксом `<leader>a` (группа `ai` в `which-key`):

| клавиши | режим | действие |
|---|---|---|
| `<leader>aa` | `n` | Открыть / скрыть правый сплит чата (`:CodeCompanionChat Toggle`). |
| `<leader>aa` | `v` | Добавить выделенный фрагмент кода в активный чат (`:CodeCompanionChat Add`). |
| `<leader>ai` | `n`, `v` | Быстрая inline-правка или вопрос в командной строке (`:CodeCompanion `). |
| `<leader>ac` | `n`, `v` | Палитра действий и всех промптов через `fzf-lua` (`:CodeCompanionActions`). |
| `<leader>at` | `v` | `/pytest`: сгенерировать `pytest`-тесты с `@pytest.mark.parametrize` и моками в новом буфере чата. |
| `<leader>ay` | `v` | `/types`: расставить строгие типы Python 3.12+ (`collections.abc`, `X \| None`) прямо в буфере (inline diff). |
| `<leader>ap` | `v` | `/pydantic`: конвертировать выделенный JSON / `dict` / SQL DDL во вложенные модели Pydantic v2. |
| `<leader>as` | `v` | `/async`: переписать синхронный I/O-фрагмент (`requests`, `psycopg`) на `asyncio` (`httpx`, `asyncpg`). |
| `<leader>af` | `n`, `v` | `/fix`: исправить код в текущей строке или выделении с автоматической передачей диагностик LSP (`ruff`, `ty`, `mypy`). |

Те же промпты можно вызывать напрямую командой `:CodeCompanion /pytest`,
`:CodeCompanion /types`, `:CodeCompanion /pydantic`, `:CodeCompanion /async`,
`:CodeCompanion /fix` или выбирать через `<leader>ac`.

### Работа с Inline-правками (дифф прямо в буфере кода)

Когда inline-промпт (`<leader>ai`, `<leader>ay`, `<leader>ap`, `<leader>as`,
`<leader>af`) предлагает изменения в файле, включается встроенный режим ревью
ханкам:

| клавиши | действие в буфере с предложенным diff |
|---|---|
| `}` / `{` | Следующий / предыдущий блок изменений (hunk). |
| `ga` | Принять блок под курсором. |
| `gr` | Отклонить блок под курсором. |
| `u` | Отменить последнее решение по блоку. |
| `g2` / `g3` | Принять все изменения / отклонить все изменения в буфере. |
| `gv` | Открыть подробный просмотр diff. |
| `q` | Остановить текущий запрос (пока модель генерирует ответ). |
| `?` | Показать всплывающую подсказку со всеми клавишами diff-режима. |

### Контекст и инструменты внутри буфера чата (`<leader>aa`)

В буфере чата работают штатные контекстные переменные (с автодополнением):

- `#buffer` / `#buffers`: приложить текущий или все открытые буферы (по умолчанию в режиме отслеживания diff).
- `#selection` / `#viewport`: передать визуальное выделение или видимую часть окна.
- `#diagnostics`: приложить диагностику LSP и код текущего буфера.
- `#diff` / `#quickfix` / `#terminal`: приложить текущий `git diff`, список quickfix или вывод последнего терминала.
- `@files` / `@agent`: выдать модели инструменты чтения/редактирования файлов или запуска команд (перед изменением файла и запуском команды запрашивается подтверждение).

Полезные клавиши внутри окна чата:

- `<CR>` (normal) / `<C-s>` (insert): отправить сообщение.
- `ga`: сменить профиль/модель в текущем чате (если ещё не выполнялись tool calls).
- `gx`: очистить историю чата.
- `gy`: скопировать ближайший блок кода в системный буфер обмена.
- `q` / `<C-c>`: остановить генерацию ответа.
- `?`: показать все локальные клавиши буфера чата.

## Практические приёмы для локальных моделей (Strata / llama.cpp)

1. **Держи контекст компактным (2K–16K токенов).** На локальном железе (12 ГБ VRAM +
   32 ГБ RAM) вместо отправки всего репозитория выделяй конкретную функцию/класс
   в visual-режиме (`V`) и вызывай `<leader>at`, `<leader>ay` или `<leader>ai`.
2. **Генерация `pytest`:** выдели функцию или класс -> `<leader>at`. В правом
   сплите за несколько секунд появится готовый набор параметризованных тестов;
   нажми `gy`, чтобы забрать код в буфер обмена и вставить в `tests/test_*.py`.
3. **JSON / сырой ответ API -> Pydantic v2:** вставь пример JSON прямо в файл,
   выдели его -> `<leader>ap` -> проверь diff и нажми `g2` (принять всё).
4. **Быстрый фикс тайпчекера/линтера:** встань на строку с предупреждением `ty`
   или `ruff` (или выдели проблемную функцию) -> `<leader>af` -> прими правку
   через `ga` / `g2`.

## Диагностика

```vim
:checkhealth codecompanion
:CodeCompanionModel status
```

Лог запросов и ответов плагина пишется в
`~/.local/state/nvim/logs/codecompanion.log`. Предупреждение `markitdown not
found` в `:checkhealth codecompanion` относится только к опциональному
инструменту чтения внешних веб-страниц и на работу с кодом не влияет.
