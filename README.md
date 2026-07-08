# BeautyBans

Cистема управления наказаниями (ban/gag/mute) и правами администраторов для Counter-Strike 1.6 серверов на AMX Mod X 1.9+.

### Компоненты

- **beautybans_admins.sma** — управление правами администраторов
- **beautybans_punishments.sma** — выдача/снятие наказаний
- **include/beautybans.inc** — библиотека для взаимодействия с API
- **5 конфигов** — настройка API, причины наказаний, временные интервалы

## Требования

- AMX Mod X 1.9+
- ReAPI (ReGameDLL)
- Модули: `easy_http`, `json` (parson)
- [Backend с REST API](https://github.com/qwingel/BeautyBans)

## Установка

1. Скомпилируйте плагины
2. Разместите `.amxx` файлы в `addons/amxmodx/plugins/`
3. Добавьте плагины в `plugins.ini`
4. Настройте конфиги в `addons/amxmodx/configs/beautybans/`:
   - `beautybans.cfg` — URL API и токен сервера
   - `beautybans_admins.cfg` — режим кэширования
   - `ban_reasons.ini` / `unban_reasons.ini` — причины наказаний
   - `timings.ini` — временные интервалы для меню

## Конфигурация

### beautybans.cfg
```
bb_api_url "http://your-backend-url"  // URL API
bb_server_token "your-uuid-token"     // Токен сервера
bb_prefix "[BeautyBans]"              // Префикс сообщений
bb_subnet "0"                         // Банить подсеть /24 (0/1)
bb_appeal_url "https://t.me/..."      // Ссылка для апелляции
bb_debug "0"                          // Режим отладки (0/1)
```

### beautybans_admins.cfg
```
bb_cache_mode "2"    // 0 = по времени, 1 = по раунду, 2 = по карте
bb_cache_ttl "300"   // TTL в секундах (только для mode=0)
```

