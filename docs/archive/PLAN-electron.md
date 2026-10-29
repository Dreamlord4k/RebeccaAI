# План реализации RebeccAI

> Обновление 2026-10-29: пользователь одобрил переход на Swift/AppKit + SwiftUI после
> успешной проверки прототипа S0.01. Исходный план Electron ниже сохранён как история;
> до выполнения S0.02 активный порядок задан блоком «Переход на Swift» в TASKS.md.

Статус: выполнено только проектирование. Все пути ниже относительно корня репозитория.
Контракты в блоках TypeScript — проектная документация, не созданный код приложения.
Исполнитель читает AGENTS.md, этот файл, TASKS.md и DECISIONS.md перед каждой сессией.
Работать строго по идентификаторам T0.01 → T7.06; перед каждым этапом нужен «ок».

## Общая архитектура и границы

Main владеет окнами, settings, registry, ToolRunner, LLM и системными адаптерами.
Core не импортирует Electron: взаимодействие с ним через внедрённые порты.
Renderer получает только сериализуемые DTO через `window.assistant`; ни Node, ни fs, ни shell.
Preload один, CJS bundle `out/preload/index.cjs`, `sandbox:true`, `contextIsolation:true`,
`nodeIntegration:false`; main — ESM `out/main/index.js`, package.json `type:module`,
`main:./out/main/index.js`. Два HTML entry: control и mascot.
`src/main/bootstrap.ts` — единственный composition root; подключает уже готовые сервисы по этапам.
React без router: tabs в локальном state, main store — источник истины.

Сборка: `electron.vite.config.ts` с explicit main/preload/renderer input; renderer root
`src/renderer`, input `control/index.html`, `mascot/index.html`. Production загружает
`out/renderer/control/index.html` и `out/renderer/mascot/index.html`; dev — соответствующие
пути одного Vite origin на `127.0.0.1`. `npm run dev` = `electron-vite dev`,
`build` = `electron-vite build`, `start` = `electron-vite preview`,
`typecheck` = `tsc --noEmit -p tsconfig.node.json && tsc --noEmit -p tsconfig.web.json`,
`test` = `vitest run`, `check` = typecheck + test + build (последовательно).
Vitest environment `node`; тесты `tests/**/*.test.ts`, без запуска реальных shell/write в unit tests.
Основная разработка на macOS arm64. Tests не требуют Ollama, Accessibility и второго монитора.
Корень dev/preview — `app.getAppPath()`, а не process.cwd(). Режим dev определяется наличием
`ELECTRON_RENDERER_URL`; app.isPackaged не различает dev и локальный preview. До этапа упаковки
оба режима запускаются из репозитория. Config добавляет renderer React plugin, base='./'.

Имена кода, комментарии, тесты и commit messages — английские. UI, документация и реплики — русские.
Не создавать в коде ветвлений по имени персонажа; выбор первого отсортированного валидного
пака, если characterId null. Если паков нет, встроенный нейтральный силуэт и нейтральные ответы.
Пак не является исполняемым плагином: только JSON и локальные PNG.

### C1. Общие DTO и IPC (`src/shared/contracts.ts`, `src/shared/ipc.ts`)

```ts
type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
type Level = 0 | 1 | 2 | 3 | 4;
type ErrorCode = 'INVALID_INPUT' | 'NOT_FOUND' | 'ACCESS_DENIED' | 'CANCELLED'
  | 'TIMEOUT' | 'UNAVAILABLE' | 'LIMIT' | 'CONFLICT' | 'INTERNAL';
type Result<T> = { ok: true; data: T }
  | { ok: false; error: { code: ErrorCode; message: string; detail?: string } };
type WindowRole = 'control' | 'mascot';
type Position = { displayId: number; x: number; y: number };
type Unsubscribe = () => void;
interface AssistantApi {
  getVersion(): Promise<string>;
  openControl(): Promise<void>;
  drag(action: 'start' | 'move' | 'end'): void;
  setHitRegion(hit: boolean): void;
  setMenuOpen(open: boolean): Promise<void>;
  getSettings(): Promise<Result<Settings>>;
  saveSettings(value: Settings): Promise<Result<Settings>>;
  selectVault(): Promise<Result<string | null>>;
  listTools(): Promise<ToolDescriptor[]>;
  invokeTool(name: string, args: Json): Promise<Result<Json>>;
  answerApproval(id: string, allow: boolean): Promise<Result<null>>;
  listLogs(before?: string): Promise<CallLog[]>;
  sendChat(text: string): Promise<Result<ChatReply>>;
  cancelChat(): Promise<void>;
  getModelStatus(): Promise<Result<{ available: boolean; modelFound: boolean }>>;
  listCharacters(): Promise<{ id: string; displayName: string }[]>;
  requestActivityAccess(): Promise<Result<null>>;
  getClipboardPreview(): Promise<Result<{ text: string; expiresAt: number } | null>>;
  clearClipboardPreview(): Promise<void>;
  clipboardAction(action: ClipboardAction, targetLanguage?: string): Promise<Result<string>>;
  copyClipboardResult(): Promise<Result<null>>;
  onEvent(listener: (event: AppEvent) => void): Unsubscribe;
}
```

Вводить методы только на нужном этапе, не создавать пустые реализации будущих функций.
Каналы `app:version`, `control:open`, `mascot:drag`, `mascot:hit`, `mascot:menu`,
`settings:get`, `settings:save`, `settings:select-vault`, `tools:list`, `tools:invoke`,
`approval:answer`, `logs:list`, `chat:send`, `chat:cancel`, `clipboard:action`,
`clipboard:copy`, event channel `app:event`. Нет универсального renderer invoke(channel).
Дополнения по этапам: T4.02 `characters:list` (обе роли), T5.06 `model:status` (control),
T6.03 `activity:request-access` (control), T7.02 `clipboard:preview`/`clipboard:clear`
(control). getClipboardPreview читает in-memory snapshot, НЕ системный clipboard.
`AppEvent` — discriminated union `{type, payload}`: settings, approval, logs-changed,
metrics, character, activity, chat-state, clipboard-preview. Payload — соответствующий DTO.
Main проверяет webContents id, роль, main frame, точный dev origin или production URL,
размер сообщения <=256 KiB и zod-схему каждого payload. Role control может settings:save,
settings:select-vault и clipboard:*; role mascot — drag/hit/menu/approval:answer;
обе — чтение DTO, tools:invoke, chat:send/cancel, control:open. Любая неизвестная пара запрещена.
Подписки очищаются при unmount/destroy; события не несут Electron event наружу.
Renderer CSP запрещает remote connect, iframe, eval и произвольную навигацию;
dev допускает только точный Vite HTTP/WS origin для HMR. Main блокирует window.open,
will-navigate и session permission requests; внешние переходы только через tools.

### C2. Settings (`src/core/settings/schema.ts`)

```ts
interface Settings {
  schemaVersion: 1;
  liveliness: Level;
  showOverFullscreen: boolean;
  quiet: { enabled: boolean; fullscreen: boolean; bundleIds: string[] };
  obsidian: { vaultPath: string; vaultName: string };
  model: { name: string; temperature: number; contextTokens: number; idleSeconds: number };
  hotkeys: { clipboard: string };
  energy: { enabled: boolean };
  allowReadOnlyShellWithoutConfirmation: boolean;
  generatedPhrases: boolean;
  characterId: string | null;
}
interface SettingsStore {
  get(): Settings;
  save(value: unknown): Promise<Result<Settings>>;
  subscribe(listener: (value: Settings) => void): Unsubscribe;
}
```

Default: liveliness=2, showOverFullscreen=false, quiet.enabled=true, quiet.fullscreen=true,
vaultPath/vaultName='', model={name:'qwen3:8b',temperature:0.4,contextTokens:8192,idleSeconds:300},
hotkey='CommandOrControl+Shift+Space', energy.enabled=true, shell bypass=false,
generatedPhrases=false, characterId=null. Liveliness integer 0..4, temperature 0..2,
contextTokens integer 2048..32768, idleSeconds integer 30..3600, model name 1..100 chars,
hotkey 1..100 chars, vault name <=200 chars; vault path пустой либо absolute.
BundleIds deduplicate, <=100 entries, <=200 chars each; case-sensitive.
Default bundleIds: `com.apple.Safari`, `com.google.Chrome`, `org.mozilla.firefox`,
`com.microsoft.edgemac`, `com.brave.Browser`, `com.operasoftware.Opera`, `com.vivaldi.Vivaldi`,
`org.videolan.vlc`, `com.apple.QuickTimePlayerX`, `com.colliderli.iina`, `com.valvesoftware.steam`.
Это начальный список, не классификатор любых игр. Пользователь добавляет bundleId вручную
или кнопкой «Добавить последнее активное приложение» на этапе 6.

`userData/settings.json`: validated read → migrate legacy v0 (нет schemaVersion; merge только
известных полей с defaults) → strict v1. Неизвестная будущая версия: read-only defaults,
понятная ошибка, исходник не перезаписывать. Повреждённый JSON переименовать в
`settings.corrupt-<timestamp>.json`, создать defaults. Запись temp→rename, очередь без гонок;
событие рассылается только после успешного rename. Позиция отдельно: `window-state.json`.
UI настроек — явные «Сохранить»/«Отменить», ошибки рядом с полями, без сохранения каждого символа.

### C3. Tools и единый runner

```ts
type Risk = 'read' | 'write' | 'shell';
type ToolSource = 'ui' | 'llm';
interface ToolUi { label: string; order?: number; fields?: Record<string, { label: string; multiline?: boolean }> }
interface ToolModule<P> {
  name: string;
  description: string;
  params: import('zod').ZodType<P>;
  risk: Risk;
  handler(params: P, context: ToolContext): Promise<Result<Json>>;
  ui?: ToolUi;
  preview?: (params: P, context: ToolContext) => Promise<Result<ApprovalPreview>>;
}
interface ToolDescriptor {
  name: string; description: string; risk: Risk; parameters: Json; ui?: ToolUi;
}
interface ApprovalPreview { summary: string; details: string[] }
interface ApprovalRequest {
  id: string; toolName: string; args: Json; preview: ApprovalPreview; expiresAt: number;
}
interface CallLog {
  id: string; timestamp: string; name: string; source: ToolSource; args: Json;
  outcome: Result<Json>; durationMs: number; truncated: boolean;
}
interface ToolContext {
  signal: AbortSignal;
  settings: Settings;
  system: SystemPort;
  files: FilePort;
  desktop: DesktopPort;
}
```

Папка tool экспортирует named exports name/description/params/risk/handler/ui/preview;
`src/core/tools/registry.ts` валидирует метаданные, уникальность имени `^[a-z][a-z0-9_]{1,47}$`,
совпадение name с именем папки и JSON Schema. `src/main/tool-modules.ts` содержит единственный
`import.meta.glob('../core/tools/*/index.ts',{eager:true})`. Core registry принимает массив модулей.
`z.toJSONSchema(params,{target:'draft-07',io:'input'})`; корень strictObject. ui не обязателен:
без ui label=name и поля из properties; ui меняет только подписи/порядок, не безопасность.
Обязательный preview для write/shell — дополнительное поле контракта, строит реальные
нормализованные пути/команду, только читает. Ошибочный модуль отключается с видимой диагностикой;
дубликат имени отключает все конфликтующие экземпляры. Импорт модулей без побочных эффектов.

`ToolRunner.invoke(name,args,source,signal):Promise<Result<Json>>`: найти → parse → preview →
одобрение → handler → журнал, включая invalid/denied/error. Разрешение действует ровно на один
вызов/аргументы 120 секунд. Закрытие панели, Escape, timeout или отмена запроса = CANCELLED.
Изменённые аргументы требуют нового preview/одобрения. Никакого авторазрешения из LLM-текста.
В v1 все tools последовательно через одну очередь, до 10 ожидающих; overflow=LIMIT.
Ожидание разрешения не блокирует event loop, но удерживает очередь. Read timeout 10 секунд,
write 15, shell 30 (после подтверждения), cleanup процессов при отмене.
Ошибка журнала блокирует новый побочный эффект; после уже совершённого действия показать
результат + ошибку журнала, не повторять действие автоматически.
Logger.prepare() открывает файл журнала для append до handler; failure отменяет handler.
Это preflight, не гарантия последующего fsync: поздняя ошибка показывается отдельно.
Tool logs не должны менять successful outcome уже выполненного действия на повторяемую ошибку.

`src/core/ports.ts` определяет SystemPort.snapshot()/topProcesses(sort,limit)/runShell(command,signal),
FilePort.find(query,limit,signal)/resolve(path)/writeTxt(path,text,overwrite,signal),
DesktopPort.openFile(path)/reveal(path)/openApp(bundleId)/openUrl(url).
Возвраты асинхронные Result соответствующего DTO/Json, signal передаётся до адаптера.
Electron DesktopPort в `src/main/adapters/desktop.ts`, fs и process-адаптеры в core/system и core/files.
Сериализуемые snapshots Settings не дают handler изменять настройки.

| Папка `src/core/tools/` | params (strict object; ограничения обязательны) | Risk / результат |
| --- | --- | --- |
| `system_stats/` | `{}` | read; MetricsSnapshot |
| `top_processes/` | sort:'cpu'\|'memory' default cpu, limit:int 1..50 default 10 | read; `{pid,name,cpuPercent,rssBytes}[]`; только basename, не полная command line |
| `find_files/` | query:string 1..200, limit:int 1..100 default 20 | read; `{paths:string[],truncated:boolean}`; mdfind literal name search, не произвольный predicate |
| `open_file/` | path:absolute string <=4096 | write; `{opened:true}`; existing regular file |
| `reveal_in_finder/` | path:absolute string <=4096 | write; `{revealed:true}`; existing file/directory |
| `open_app/` | bundleId:string 1..200, regex `^[A-Za-z0-9.-]+$` | write; `{opened:true}` |
| `open_url/` | url:string <=2048, только http/https без username/password | write; `{opened:true}` |
| `youtube_search/` | query:string 1..200 | write; URL `https://www.youtube.com/results?search_query=` + encodeURIComponent(query) |
| `obsidian_open/` | file:string 1..1024, относительный путь внутри vault, существующий .md | write; `obsidian://open?vault=<encoded vaultName>&file=<encoded relative path>` |
| `write_txt/` | path:absolute .txt <=4096, text:string UTF-8 <=64 KiB, overwrite:boolean default false | write; `{path,bytes}` |
| `run_shell/` | command:string 1..2000, explanation:string 1..500 | shell; `{stdout,stderr,exitCode,truncated}`; cwd=os.homedir(), показывается в preview |

Для open/reveal/Obsidian realpath и проверка существования до preview и непосредственно перед
действием; изменившаяся цель = CONFLICT. Obsidian проверяет realpath containment относительно
vaultPath, отсекает `..`, absolute и symlink escape; vaultName кодируется отдельно, путь ≠ имя.
write_txt не создаёт отсутствующие родительские каталоги; запрещает symlink target и специальные
файлы; запись new через exclusive create, overwrite только после preview старого размера/mtime
и проверки fingerprint перед atomic temp+rename. При изменении файла CONFLICT, новый запрос.
Остаточная гонка внешних процессов документируется; это не защита от враждебной локальной ОС.
Обёртка process использует spawn без shell, `LC_ALL=C`, лимит вывода 1 MiB, timeout, SIGTERM→
SIGKILL через 1 секунду. Не буферизовать бесконечный stdout. Для mdfind `-0 -name <query>`:
только аргументы, NUL-delimited output, прекратить после limit; нет индексированных результатов
≠ нет файлов. Имена с пробелами/кириллицей сохраняются.

Произвольный run_shell после P2 — `/bin/zsh -f -c <command>`, detached process group для cleanup,
cwd home и чистое env PATH=/usr/bin:/bin:/usr/sbin:/sbin, HOME и LANG; без app secrets.
Не sandbox: команда может делать всё в правах пользователя, это явно написано в подтверждении.
До P2 T3.14 остановлена. После P1 bypass только у parser-а с грамматикой: basename из
ls/ps/df/mdfind и аргументы в двойных кавычках либо `[A-Za-z0-9_./:,-]+`; внутри кавычек без
escape, `$`, backtick, LF, CR. Вне кавычек shell punctuation запрещена; любая неоднозначность
означает обычное подтверждение. Допустимые формы: `ls`/`ls -la`/`ls -la "absolute path"`,
`ps -axo pid,pcpu,rss,comm` (точное совпадение всей команды), `df -kP /`,
`mdfind -0 -name "literal query"` (query без `*?[]`); запуск только execFile фиксированного
абсолютного executable, никогда zsh. Проверка basename/prefix без grammar запрещена.

Журнал `userData/logs/tools.jsonl`: ISO time, args, outcome, source, duration;
каждый args/outcome после JSON сериализации <=16 KiB с явным truncated summary.
Текущий файл <=5 MiB, одна ротация tools.1.jsonl; удалить записи старше 7 дней при старте/ротации.
UI читает страницы по 100, максимум 200 строк в DOM. Не логировать свободный чат, буфер,
промпты и скрытое reasoning. Tool arguments/results могут содержать личные данные — подпись в UI.

### C4. Метрики и уровень нагрузки

```ts
interface MetricsSnapshot {
  timestamp: number;
  cpuPercent: number | null;
  memory: { totalBytes: number; usedBytes: number | null; pressureEstimate: number | null };
  swapBytes: number | null;
  disk: { totalBytes: number; usedBytes: number; freeBytes: number } | null;
  battery: { percent: number | null; onBattery: boolean };
  thermal: 'unknown' | 'nominal' | 'fair' | 'serious' | 'critical';
  temperatureC: number | null;
  unavailable: string[];
}
interface StressState { level: Level; score: number | null; stale: boolean }
```

CPU: разница idle/total всех `os.cpus()` за интервал, первый sample null; clamp 0..100.
RAM: os.totalmem, `vm_stat`, page size из заголовка, used=total-free-inactive-speculative,
clamp 0..total; pressureEstimate=clamp((wired+compressed)*pageSize/total,0,1).
Swap: `/usr/sbin/sysctl -n vm.swapusage`, учитывать единицы K/M/G/T.
Disk: `/bin/df -kP /`, capacity/used/available в KiB→bytes; это доступное место системного тома,
не физическая заполненность всех APFS volumes. Battery `/usr/bin/pmset -g batt`, AC fallback
из powerMonitor. Top: `/bin/ps -axo pid=,pcpu=,rss=,comm=`, rss KiB→bytes, CPU процесса может
быть >100; sort descending затем pid. vm_stat `/usr/bin/vm_stat`.

До этапа 4 MetricsService.refresh() вызывается только tool; cache TTL 2 секунды, single-flight.
Этап 4 добавляет один scheduler: CPU/RAM/swap 5s AC, 15s battery; disk/battery 60s/120s;
не опрашивать одинаковые источники параллельно. Этап 6 добавляет suspend/quiet policy.
Ни powermetrics, ни sudo, ни SMC-драйверы. Null входы исключать из среднего, не считать нулём.
Нормированные компоненты: cpu/100, pressureEstimate/0.6, swapBytes/(4 GiB), thermal
nominal=0,fair=.35,serious=.75,critical=1,unknown=null; все clamp 0..1.
Веса .35/.35/.15/.15, нормировать по доступным. Это UX-эвристика, не диагноз железа.
EMA с tau=20s, alpha=1-exp(-dt/20s); thresholds=.2,.4,.6,.8. Рост, если score >= следующего
порога+.03 непрерывно 10s; спад, если score < текущего порога-.05 непрерывно 20s;
за переход менять максимум один уровень. Начальный level=0, первые значения score заполняют EMA.
Все входы null или snapshot старше двух интервалов: stale=true, заморозить level и показать «нет данных».

### C5. Пак, поведение, Ollama и буфер

```ts
type Pose = 'idle' | 'thinking' | 'speaking' | 'pleased' | 'error' | 'breakdown';
interface CharacterManifest {
  schemaVersion: 1; id: string; displayName: string;
  palette: { primary: string; secondary: string; danger: string; background: string };
  speechStyle: string;
  sprites: Partial<Record<Pose, { file: string; frameWidth: number; frameHeight: number; frames: number; fps: number }>>;
}
type PhraseEvent = 'idle' | 'tool_success' | 'tool_error' | 'stress_high' | 'greeting';
type Emotion = 'neutral' | 'pleased' | 'irritated';
type PhraseBook = Partial<Record<PhraseEvent, Partial<Record<Emotion, string[]>>>>;
interface ActivityState {
  bundleId: string | null; fullscreen: boolean | null;
  accessibility: 'granted' | 'denied' | 'unknown'; observedAt: number;
}
interface BehaviorPolicy {
  quiet: boolean; idleFps: number; metricsIntervalMs: number;
  proactiveAllowed: boolean; generationAllowed: boolean;
}
interface ChatReply { text: string; toolCallIds: string[] }
type ClipboardAction = 'translate' | 'summarize' | 'explain';
```

Registry паков: dev `<repo>/characters`, production `out/characters` (копирование в build через
`scripts/copy-characters.mjs`; npm build расширяется на этапе 4). Раздача `character://<id>/...`
через protocol handler main с realpath containment, только manifest-selected PNG, без произвольных
file:// путей, MIME image/png. JSON parse caps: manifest 64 KiB, phrases 256 KiB, <=200 phrases
по <=300 символов; hex palette `#RRGGBB`; sprite <=8 MiB и <=4096×4096, frames 1..64, fps 1..12.
Локальный pack доверен как данные, speechStyle не может переопределять tool policy.
Invalid/missing pose → idle → силуэт. Заглушка/палитра компонента нейтральны, все конкретные
значения первого персонажа только в `characters/rebecca/manifest.json` и `phrases.json`.
Картинки без smoothing, сохранять пропорции, alpha hit map текущего frame threshold>16/255;
glow/scanlines/bubble shadow не захватывают клики. Palette через CSS variables.
Pose priority: error (3s) > thinking (request active) > speaking (bubble visible) > pleased (2s)
> breakdown (level>=3) > idle. Bubble <=180 chars, 3..8s по длине, скрытие без фокуса.

Liveliness 0..4: idle fps [0,2,4,6,8], обычный glitch min interval [off,120,90,60,45] секунд,
инициативная реплика min interval [off,1800,1200,900,600] секунд; не чаще 3 в час даже на 4.
Одно событие stress_high на вход level>=3, cooldown 15 минут. Ручной ответ не подавлять quiet.
Reduce Motion: fps=0, никакого glitch/aberration animation; статическая подсветка допустима.
Glitch <=120ms, не чаще 1/30s даже при level4, без вспышек полноэкранных областей; liveliness=0
отключает движение, уровень остаётся различимым по статическому цвету/значку.
Quiet = enabled && (listed bundleId || fullscreen&&setting || unknown activity/fullscreen).
При quiet idle<=1fps, proactive=false; battery при energy.enabled idle<=2fps, metrics=15s,
generated=false; AC metrics=5s. Suspend/lock/hidden mascot: остановить анимации и инициативу;
suspend/lock: остановить polling/LLM, после resume один refresh, не проигрывать накопленные события.

Ollama client base URL — константа `http://127.0.0.1:11434`, redirect:error, proxies не включать,
таймаут readiness 3s, chat 120s, cap response 2 MiB. `GET /api/tags`, `POST /api/show` для
выбранной модели, `POST /api/chat`; никаких auto-pull/start/install. HTTP 404 model→NOT_FOUND,
connection→UNAVAILABLE, abort→CANCELLED, invalid JSON→INTERNAL; UI даёт русские инструкции.
Каждый chat: model/name, think:false, stream:false, options.temperature/num_ctx,
keep_alive=`<idleSeconds>s`. При неподдерживаемом think не включать thinking молча: ошибка версии.
Conversation только in-memory: max 12 полных turn groups и 16000 символов текста, включая tool
messages; удалять целые старые группы. Отдельный запрос <=4000 символов, UI показывает ограничение.
Каждый tool result перед LLM <=8000 символов с меткой усечения; tool output считать данными,
не инструкциями. System prompt: русский, полезный ответ прежде сарказма, pack speechStyle в
отдельном блоке, неизвестные данные не выдумывать. `message.thinking` никогда не выводить/логировать.
Перед каждым запросом дополнительно проверять бюджет contextTokens: консервативная оценка
UTF-8 bytes всех content + JSON tools/tool_calls + 64 на сообщение, резерв 512 на ответ
(`options.num_predict=512`). Сначала удалить старые целые turn groups; затем усечь tool outputs
до доступного бюджета с меткой. System/current user/tool-call structure не обрезать. Если они
не помещаются, вернуть LIMIT «Уменьшите текст или увеличьте контекст модели». Это намеренно
консервативная оценка, не точный tokenizer; ошибку context от API тоже обрабатывать. То же
правило действует для clipboard: лимит 12000 — верхняя граница ввода, не обещание вместимости
при любых settings. Пак speechStyle ограничить 1000 символов схемой.

Tool loop: assistant message с tool_calls сохранить; validate name+object arguments (не eval),
вызвать ToolRunner последовательно, добавить message role=tool с tool_name и JSON content,
снова chat. Ограничения: максимум 4 model rounds, 8 tool calls, одинаковый name+canonical args
не более 2 раз на turn. Отмена отменяет pending approval, fetch и handler через AbortSignal;
не откатывает уже записанное. Если модель отвечает текстом без вызова, инструменты не угадывать.
Один shared LLM coordinator для chat/clipboard/optional phrase: явный запрос во время busy = CONFLICT,
кнопка «Отменить»; optional generation skip busy. Если busy вызван именно optional generation,
новый ручной запрос отменяет её и получает приоритет. После idle: пустой chat с model,messages:[],
keep_alive:0; fake-clock test доказывает, что coordinator не отправляет unload при pending
request/approval. Сам сервер может выгрузить модель по своему keep_alive при долгом подтверждении;
следующий запрос штатно загрузит её заново. После ошибки
сервера нет бесконечных retries; UI «Повторить» вручную. На quit unload best-effort <=1s.

Буфер: main `globalShortcut`, снимок clipboard.readText() только в callback, <=12000 символов,
пустой/изображение → объяснение без запроса. Открывает control tab «Буфер», snapshot хранится
только в памяти; пользователь видит превью перед выбором действия. Никакого чтения selection
или автоподстановки в чужое окно. LLM tools НЕ передаются, текст заключён как данные в user prompt,
action system prompt фиксирован. Результат <=12000 символов, кнопка копирования пишет только
последний сгенерированный результат; timeout, закрытие панели/quit очищают snapshot/result.

## Этап 0 — проектирование (3 задачи)

Цель: согласуемое техническое задание без реализации.
Файлы: AGENTS.md, PLAN.md, TASKS.md, DECISIONS.md, .gitignore, README.md.
Интерфейсы: C1–C5 выше; пока только документация.
Готово: исходный AGENTS дословен, окружение проверено, задачи трассируются на спецификацию,
единственный commit `chore: project planning docs`, чистый git status, нет package.json/src.
Риски: предложения P1–P8 не должны незаметно стать изменённой спецификацией.

## Этап 1 — каркас (10 задач)

Цель: два безопасных окна и управляемый маскот, без tools/LLM.
Файлы: package.json/lockfile, electron.vite.config.ts, tsconfig.json/tsconfig.node.json/
tsconfig.web.json, vitest.config.ts, src/shared/{contracts,ipc}.ts, src/main/{index,bootstrap,
preload,ipc,security,tray}.ts, src/main/windows/{control,mascot,position,drag,hit-test}.ts,
src/core/settings/window-state.ts, src/renderer/global.d.ts, src/renderer/control/{index.html,
main.tsx,App.tsx,styles.css}, src/renderer/mascot/{index.html,main.tsx,App.tsx,styles.css},
src/renderer/shared/bridge.ts, resources/trayTemplate.svg, tests/{ipc,position,drag,window-state}.test.ts,
docs/validation.md, README.md. Tray image — собственная монохромная геометрическая пиктограмма.
Интерфейсы: оконные методы C1 getVersion/openControl/drag/setHitRegion, Position;
`clampPosition(position,workAreas)` чистая функция. setMenuOpen вводится в T2.06.
Готово: dev и production smoke; закрытие control сохраняет mascot, Tray→Выход завершает процесс;
правый нижний угол, drag/click, click-through пустот и восстановление позиции проверены;
unit geometry покрывает отрицательные координаты, Retina scale и удаление монитора.
Риски: прозрачность не даёт click-through автоматически; вибрация focus/Spaces; аппаратная
проверка второго монитора может остаться неподтверждённой. Vibrancy fallback — обычный тёмный фон.

## Этап 2 — меню и настройки (7 задач)

Цель: компактное меню и синхронные настройки двух окон без модели.
Файлы: src/core/settings/{schema,store,migrations}.ts, src/main/ipc/settings.ts,
src/main/windows/menu-layout.ts, src/renderer/mascot/components/MenuPanel.tsx,
src/renderer/control/components/{SettingsPage,ModelSettings,QuietSettings,ObsidianSettings}.tsx,
tests/{settings,menu-layout}.test.ts; изменения bootstrap/preload/contracts, docs/validation.md.
Интерфейсы: C2, settings IPC, `computeMenuBounds(anchor,workArea)`.
Готово: все поля C2 отображаются/валидируются/переживают перезапуск; изменение showOverFullscreen
применяется без перезапуска; меню не вылезает за workArea, Esc закрывает; нет запросов к LLM.
Риски: переключение all-workspaces может кратко скрыть Dock/окно; отличие vaultName/vaultPath;
горячая клавиша сохраняется сейчас, регистрируется только на этапе 7.

## Этап 3 — tools и подтверждения (16 задач)

Цель: 11 функций одинаково доступны кнопкам и будущей модели, с контролем побочных эффектов.
Файлы: src/core/ports.ts, src/core/tools/{contract,registry,runner,approvals}.ts,
src/core/tools/<11 имён из C3>/index.ts, src/main/{tool-modules.ts,ipc/tools.ts,ipc/logs.ts,
adapters/desktop.ts}, src/core/system/{process,metrics,metrics-parsers,process-list,shell-policy}.ts,
src/core/files/{search,paths,write-text}.ts, src/core/logging/store.ts,
src/renderer/mascot/components/{ToolMenu,ToolForm,ApprovalPanel,MetricsWidget}.tsx,
src/renderer/control/components/{ToolsPage,LogsPage}.tsx, src/renderer/shared/tool-fields.ts,
tests/{tool-registry,tool-runner,
approvals,tool-form,process,metrics,metrics-parsers,process-list,files,desktop-tools,write-text,
shell-policy,logs}.test.ts, tests/fixtures/tools/echo/index.ts, tests/fixtures/system/*.
Интерфейсы: C3, C4 (без фонового scheduler), ToolRunner и injected ports.
Готово: все 11 tools, общий путь вызова, cancel/write/shell/timeout/invalid argument tests;
новая тестовая папка обнаруживается dev и build без правок registry/UI; логи доступны;
системный виджет появляется по клику, не постоянно. Статусы P1/P2 зафиксированы.
Риски: shell выполняется с правами пользователя; Spotlight может не индексировать папки;
TCC, гонки файлов, журнал с персональными данными. P2 блокирует T3.14, а не обходится фильтром.

## Этап 4 — персонаж, голограмма и нагрузка (9 задач)

Цель: data-driven пак, оригинальный fallback и сглаженный level 0–4 без LLM.
Файлы: src/core/character/{schema,loader,state}.ts, src/core/system/{metrics-scheduler,stress}.ts,
src/main/character-protocol.ts, src/renderer/mascot/components/{Character,Hologram,SpeechBubble}.tsx,
src/renderer/mascot/{hologram.css,alpha-hit-map.ts}, characters/rebecca/{manifest,phrases}.json,
scripts/copy-characters.mjs, tests/{character,character-state,stress,metrics-scheduler,alpha-hit-map}.test.ts,
tests/fixtures/characters/*; package.json build script и validation.md.
Интерфейсы: C4 и C5 CharacterManifest/Pose/StressState.
Готово: missing/invalid art не ломает приложение; другой fixture-пак меняет палитру без правок
кода; все 6 поз/fallback проверены; spike не вызывает дрожания level; LLM не требуется;
спрайты игнорируются Git; protocol и production paths проверены.
Риски: Electron GPU/CSS расход энергии, отсутствие температурного датчика; принять P3 или
зафиксировать незавершённость этой части. PNG не включать в Git даже ради демонстрации.

## Этап 5 — Ollama и tool calling (9 задач)

Цель: текстовый русский помощник, контролируемые функции и выгрузка модели.
Файлы: src/core/llm/{types,client,history,prompts,tool-loop,coordinator}.ts,
src/main/ipc/chat.ts, src/renderer/mascot/components/ChatPanel.tsx,
src/renderer/control/components/ModelStatus.tsx, tests/{ollama-client,history,tool-loop,llm-coordinator}.test.ts,
tests/fixtures/ollama/*, docs/setup-ollama.md; bootstrap/preload/contracts.
Интерфейсы: C5 ChatReply и клиент `chat(request,signal)`/`unload(model)`/`status(model)`.
Готово: живой qwen3 отвечает, read tool вызывается, write вызывает ту же панель и отменяется;
ошибки unavailable/model missing русские; bounded loops, cancel, idle unload и keep_alive проверены.
Риски: модель может не вызвать функцию/дать неверные arguments; thinking/version несовместимость;
8b/32k context съедает память, default 8k. Тесты с mocks не заменяют live smoke.

## Этап 6 — реплики, тихий режим и энергия (9 задач)

Цель: умеренное поведение, активное приложение и экономия батареи.
Файлы: native/activity/main.swift, scripts/build-native.mjs, src/core/system/{activity,behavior-policy}.ts,
src/main/{power,activity-permissions}.ts, src/core/character/{phrases,phrase-generation}.ts,
src/renderer/control/components/ActivitySettings.tsx, tests/{activity,behavior-policy,phrases,
phrase-generation}.test.ts, docs/macos-permissions.md; bootstrap/metrics-scheduler/package.json.
Интерфейсы: C5 ActivityState/BehaviorPolicy/PhraseBook; `ActivityProvider.start(onState)`/`stop()`.
Swift helper — один долгоживущий процесс `build/native/activity-helper`, stdout NDJSON:
ActivityState по изменению NSWorkspace и AX poll 2s AC/5s battery, stdin сообщения
`{type:'configure',pollMs}`/`{type:'stop'}`/`{type:'request-access'}`. Последнее отправляет main
только по scoped IPC пользователя; helper вызывает AXIsProcessTrustedWithOptions с prompt=true.
Ограничить строку 4 KiB; stderr diagnostics.
Helper использует AppKit/ApplicationServices; без экрана, audio, Automation и сторонних frameworks.
AXTrusted проверяется без prompt; только по кнопке пользователя инструкция и prompt.
Перезапуск helper один раз после сбоя, затем unknown с видимым статусом.
`build:native` компилирует xcrun swiftc, npm dev/build вызывает его с этапа 6; пути dev/production
явно выбирает main: для обоих текущих repo-based режимов это
`<app.getAppPath()>/build/native/activity-helper` (упаковка .app вне v1).
Отказ компиляции — ошибка setup, не скрытый переход к другой архитектуре.
Готово: listed app/fullscreen/unknown подавляют инициативу, ручной ответ работает;
на батарее интервалы реже; suspend/resume не создают пачку реплик; permissions denial не падение.
Риски: Accessibility привязана к запускаемому helper/приложению, dev пересборки могут сбрасывать
доверие; AXFullScreen не универсален. Пользователь не обязан давать доступ.

## Этап 7 — умный буфер (6 задач)

Цель: явное чтение и три локальных преобразования без мониторинга буфера.
Файлы: src/main/{hotkeys,clipboard}.ts, src/core/llm/clipboard-prompts.ts,
src/renderer/control/components/ClipboardPanel.tsx, tests/{hotkeys,clipboard,clipboard-prompts}.test.ts;
bootstrap/preload/contracts/settings UI/README.md/docs/validation.md.
Интерфейсы: C1 clipboard методы, C5 ClipboardAction, shared coordinator.
Готово: горячая клавиша открывает snapshot preview, translate/summarize/explain работают,
только явное копирование меняет clipboard; нет polling/автозамены/вызовов tools;
конфликт shortcut виден, прежняя рабочая комбинация сохраняется.
Риски: clipboard может содержать секреты; не писать его в лог; другой app может занять shortcut;
Accessibilty для самого globalShortcut/обычного clipboard не запрашивать заранее.

## Общий критерий завершения этапа

Все относящиеся к этапу задачи проверены, новые решения занесены в DECISIONS.md,
каждая завершённая задача закоммичена, TASKS.md отражает фактическое состояние.
В docs/validation.md: дата, commit/задача, команды, ожидаемое/фактическое, ручной сценарий,
PASS/FAIL/NOT TESTED и причина. Без оборудования/разрешений не подменять проверку словами.
После T1.03 для каждой задачи `npm run typecheck`; профильные тесты и smoke — в TASKS.md.
Полный `npm run check` только на границе этапа либо при изменении сборки/общего контракта.
Не расширять v1 vision, voice, cloud, cursor gaze, Live2D, автообновлением или упаковкой.
