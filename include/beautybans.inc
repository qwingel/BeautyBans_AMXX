#if defined _beautybans_included
    #endinput
#endif
#define _beautybans_included
#define _beautybans_admins

#include <amxmodx>
#include <amxmisc>
#include <easy_http>
#include <json>

#define BB_VERSION "1.0.0"
#define BB_MAX_URL_LENGTH 256
#define BB_MAX_TOKEN_LENGTH 64
#define BB_MAX_REASON_LENGTH 128
#define BB_MAX_FLAGS_LENGTH 32
#define BB_MAX_GROUP_LENGTH 64
#define BB_MAX_STEAMID_LENGTH 32

#define BB_HTTP_TIMEOUT 3000
#define BB_CACHE_TTL 300

enum BB_CacheMode {
    BB_CACHE_TIME = 0,      
    BB_CACHE_ROUND,        
    BB_CACHE_MAP          
}

enum BB_PunishmentType {
    BB_PUNISHMENT_BAN = 0,
    BB_PUNISHMENT_MUTE,
    BB_PUNISHMENT_GAG
}

new const BB_PunishmentNames[][] = {
    "ban",
    "mute",
    "gag"
}

enum _:AdminData {
    bool:Admin_IsValid,
    bool:Admin_IsAdmin,
    Admin_Flags[BB_MAX_FLAGS_LENGTH],
    Admin_Immunity,
    Admin_Group[BB_MAX_GROUP_LENGTH]
}

enum _:PunishmentData {
    BB_PunishmentType:Punishment_Type,
    Punishment_Reason[BB_MAX_REASON_LENGTH],
    Punishment_ExpiresAt[32],
    Punishment_RemainingMinutes,
    bool:Punishment_IsPermanent
}

new g_ApiUrl[BB_MAX_URL_LENGTH];
new g_ServerToken[BB_MAX_TOKEN_LENGTH];
new g_AdminCache[33][AdminData];

// Cvars
new g_CvarApiUrl;
new g_CvarServerToken;
new g_CvarDebug;
new g_CvarPrefix;
new g_CvarSubnet;

new g_Prefix[32];

// forwards

/**
 * Вызывается когда проверка админа завершена
 */
new g_ForwardAdminChecked;
new g_FwdReturn;

/**
 * Вызывается когда проверка наказаний завершена
 * forward BB_OnPunishmentsChecked(id, bool:is_banned, const reason[], const admin[],
 *          const created_at[], const expires_at[], duration, remaining_minutes, bool:is_permanent)
 */
new g_ForwardPunishmentsChecked;

/**
 * Вызывается когда наказание успешно выдано
 * forward BB_OnPunishmentAdded(admin_id, target_id, BB_PunishmentType:type, punishment_id, const reason[])
 */
new g_ForwardPunishmentAdded;

/**
 * Вызывается когда наказание снято
 * forward BB_OnPunishmentRemoved(admin_id, BB_PunishmentType:type, removed_count, const target_steamid[])
 */
new g_ForwardPunishmentRemoved;

/**
 * Вызывается когда нужно применить gag/mute на игроке (при подключении или выдаче)
 * forward BB_OnApplyPunishment(id, BB_PunishmentType:type, const reason[], const expires_at[], remaining_minutes)
 */
new g_ForwardApplyPunishment;

/**
 * Вызывается в начале получения списка наказаний
 * forward BB_OnPunishmentsListStart(admin_id, count)
 */
new g_ForwardPunishmentsListStart;

/**
 * Вызывается для каждого элемента списка
 * forward BB_OnPunishmentItem(admin_id, const steamid[], const name[], const reason[], BB_PunishmentType:type)
 */
new g_ForwardPunishmentItem;

/**
 * Вызывается после завершения парсинга списка
 * forward BB_OnPunishmentsListReady(admin_id)
 */
new g_ForwardPunishmentsListReady;

// init
stock BB_Init() {
    g_CvarApiUrl = create_cvar("bb_api_url", "http://localhost/beautybans", FCVAR_PROTECTED);
    g_CvarServerToken = create_cvar("bb_server_token", "", FCVAR_PROTECTED);
    g_CvarDebug = create_cvar("bb_debug", "0");
    g_CvarPrefix = create_cvar("bb_prefix", "[BeautyBans]");
    g_CvarSubnet = create_cvar("bb_subnet", "0");
}

stock BB_LoadConfig() {
    get_pcvar_string(g_CvarApiUrl, g_ApiUrl, charsmax(g_ApiUrl));
    get_pcvar_string(g_CvarServerToken, g_ServerToken, charsmax(g_ServerToken));
    get_pcvar_string(g_CvarPrefix, g_Prefix, charsmax(g_Prefix));

    BB_Log("Config loaded: API=%s, Token=%s", g_ApiUrl, g_ServerToken[0] ? "***" : "EMPTY");
}

// api

/**
 * Проверить права администратора
 *
 * @param id        ID игрока
 * @return          true если запрос отправлен, false если ошибка
 */
stock bool:BB_CheckAdmin(id) {
    if (!is_user_connected(id)) {
        return false;
    }

    if (g_AdminCache[id][Admin_IsValid]) {
        BB_Log("Using cached admin data for player #%d", id);

        ExecuteForward(g_ForwardAdminChecked, g_FwdReturn, id, g_AdminCache[id][Admin_IsAdmin],
            g_AdminCache[id][Admin_Flags], g_AdminCache[id][Admin_Immunity], g_AdminCache[id][Admin_Group]);

        return true;
    }

    new steamid[BB_MAX_STEAMID_LENGTH];
    get_user_authid(id, steamid, charsmax(steamid));

    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/administration/api/check/", g_ApiUrl);

    new json[512];
    formatex(json, charsmax(json), "{^"server_token^":^"%s^",^"steam_id^":^"%s^"}",
        g_ServerToken, steamid);

    BB_Log("Checking admin: %s (ID: %d)", steamid, id);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[1];
    user_data[0] = id;
    ezhttp_option_set_user_data(options, user_data, 1);

    ezhttp_post(url, "BB_OnAdminCheckComplete", options);

    return true;
}

/**
 * Проверить наказания игрока
 *
 * @param id        ID игрока
 * @return          true если запрос отправлен
 */
stock bool:BB_CheckPunishments(id) {
    if (!is_user_connected(id)) {
        return false;
    }

    new steamid[BB_MAX_STEAMID_LENGTH], ip[32];
    get_user_authid(id, steamid, charsmax(steamid));
    get_user_ip(id, ip, charsmax(ip), 1);
    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/punishments/api/check/", g_ApiUrl);

    new json[512];
    formatex(json, charsmax(json), "{^"server_token^":^"%s^",^"steam_id^":^"%s^",^"player_ip^":^"%s^"}",
        g_ServerToken, steamid, ip);

    BB_Log("Checking punishments: %s (IP: %s, ID: %d)", steamid, ip, id);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[1];
    user_data[0] = id;
    ezhttp_option_set_user_data(options, user_data, 1);

    ezhttp_post(url, "BB_OnPunishmentsCheckComplete", options);

    return true;
}

/**
 * Выдать наказание
 *
 * @param admin_id          ID админа (0 = консоль);
 * @param target_id         ID цели
 * @param type              Тип наказания
 * @param reason            Причина
 * @param duration          Длительность в минутах (0 = перманент);
 * @param ban_subnet        Банить подсеть
 */
stock BB_AddPunishment(admin_id, target_id, BB_PunishmentType:type, const reason[], duration, bool:ban_subnet = false) {
    if (!is_user_connected(target_id)) {
        return;
    }

    new target_steamid[BB_MAX_STEAMID_LENGTH], target_name[32], target_ip[32];
    get_user_authid(target_id, target_steamid, charsmax(target_steamid));
    get_user_name(target_id, target_name, charsmax(target_name));
    get_user_ip(target_id, target_ip, charsmax(target_ip), 1);

    new admin_steamid[BB_MAX_STEAMID_LENGTH];
    if (admin_id > 0 && is_user_connected(admin_id)) {
        get_user_authid(admin_id, admin_steamid, charsmax(admin_steamid));
    } else {
        copy(admin_steamid, charsmax(admin_steamid), "null");
    }

    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/punishments/api/add/", g_ApiUrl);

    new escaped_reason[BB_MAX_REASON_LENGTH * 2], escaped_name[64];

    new final_reason[BB_MAX_REASON_LENGTH];
    if (reason[0]) {
        copy(final_reason, charsmax(final_reason), reason);
    } else {
        copy(final_reason, charsmax(final_reason), "Server rules violation");
    }

    BB_JsonEscape(final_reason, escaped_reason, charsmax(escaped_reason));
    BB_JsonEscape(target_name, escaped_name, charsmax(escaped_name));

    new bool:subnet = ban_subnet || (type == BB_PUNISHMENT_BAN && get_pcvar_num(g_CvarSubnet) != 0);

    new json[1024];
    if (equal(admin_steamid, "null")) {
        formatex(json, charsmax(json),
            "{^"server_token^":^"%s^",^"admin_steam_id^":null,^"target_steam_id^":^"%s^",^"target_name^":^"%s^",^"target_ip^":^"%s^",^"punishment_type^":^"%s^",^"reason^":^"%s^",^"duration^":%d,^"ban_subnet^":%s}",
            g_ServerToken, target_steamid, escaped_name, target_ip, BB_PunishmentNames[_:type], escaped_reason, duration, subnet ? "true" : "false");
    } else {
        formatex(json, charsmax(json),
            "{^"server_token^":^"%s^",^"admin_steam_id^":^"%s^",^"target_steam_id^":^"%s^",^"target_name^":^"%s^",^"target_ip^":^"%s^",^"punishment_type^":^"%s^",^"reason^":^"%s^",^"duration^":%d,^"ban_subnet^":%s}",
            g_ServerToken, admin_steamid, target_steamid, escaped_name, target_ip, BB_PunishmentNames[_:type], escaped_reason, duration, subnet ? "true" : "false");
    }

    BB_Log("Adding punishment: %s -> %s (%s, %d min)", admin_steamid, target_steamid, BB_PunishmentNames[_:type], duration);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[3];
    user_data[0] = admin_id;
    user_data[1] = target_id;
    user_data[2] = _:type;
    ezhttp_option_set_user_data(options, user_data, 3);

    ezhttp_post(url, "BB_OnPunishmentAddComplete", options);
}

/**
 * Снять наказание
 *
 * @param admin_id          ID админа (0 = консоль);
 * @param target_steamid    Steam ID цели
 * @param type              Тип наказания (-1 = все типы);
 * @param reason            Причина снятия
 */
stock BB_RemovePunishment(admin_id, const target_steamid[], BB_PunishmentType:type = BB_PunishmentType:-1, const reason[] = "Removed by admin") {
    new admin_steamid[BB_MAX_STEAMID_LENGTH];
    if (admin_id > 0 && is_user_connected(admin_id)) {
        get_user_authid(admin_id, admin_steamid, charsmax(admin_steamid));
    } else {
        copy(admin_steamid, charsmax(admin_steamid), "null");
    }

    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/punishments/api/remove/", g_ApiUrl);

    new escaped_reason[BB_MAX_REASON_LENGTH * 2];
    BB_JsonEscape(reason, escaped_reason, charsmax(escaped_reason));

    new json[1024];
    if (type == BB_PunishmentType:-1) {
        if (equal(admin_steamid, "null")) {
            formatex(json, charsmax(json),
                "{^"server_token^":^"%s^",^"admin_steam_id^":null,^"target_steam_id^":^"%s^",^"reason^":^"%s^"}",
                g_ServerToken, target_steamid, escaped_reason)
        } else {
            formatex(json, charsmax(json),
                "{^"server_token^":^"%s^",^"admin_steam_id^":^"%s^",^"target_steam_id^":^"%s^",^"reason^":^"%s^"}",
                g_ServerToken, admin_steamid, target_steamid, escaped_reason)
        }
    } else {
        if (equal(admin_steamid, "null")) {
            formatex(json, charsmax(json),
                "{^"server_token^":^"%s^",^"admin_steam_id^":null,^"target_steam_id^":^"%s^",^"punishment_type^":^"%s^",^"reason^":^"%s^"}",
                g_ServerToken, target_steamid, BB_PunishmentNames[_:type], escaped_reason)
        } else {
            formatex(json, charsmax(json),
                "{^"server_token^":^"%s^",^"admin_steam_id^":^"%s^",^"target_steam_id^":^"%s^",^"punishment_type^":^"%s^",^"reason^":^"%s^"}",
                g_ServerToken, admin_steamid, target_steamid, BB_PunishmentNames[_:type], escaped_reason)
        }
    }

    BB_Log("Removing punishment: %s from %s (type: %d)", admin_steamid, target_steamid, type);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[2 + BB_MAX_STEAMID_LENGTH];
    user_data[0] = admin_id;
    user_data[1] = _:type;
    new slen = strlen(target_steamid);
    if (slen >= BB_MAX_STEAMID_LENGTH) slen = BB_MAX_STEAMID_LENGTH - 1;
    for (new i = 0; i < slen; i++) {
        user_data[2 + i] = target_steamid[i];
    }
    user_data[2 + slen] = 0;
    ezhttp_option_set_user_data(options, user_data, 2 + slen + 1);

    ezhttp_post(url, "BB_OnPunishmentRemoveComplete", options);
}

/**
 * Поиск наказаний по нику/SteamID
 *
 * @param admin_id          ID админа
 * @param query             Поисковый запрос
 * @param type              Тип наказания
 */
stock BB_SearchPunishments(admin_id, const query[], BB_PunishmentType:type) {
    if (!is_user_connected(admin_id)) {
        return;
    }

    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/punishments/api/search/", g_ApiUrl);

    new admin_steamid[BB_MAX_STEAMID_LENGTH];
    get_user_authid(admin_id, admin_steamid, charsmax(admin_steamid));

    new escaped_query[128];
    BB_JsonEscape(query, escaped_query, charsmax(escaped_query));

    new json[1024];
    formatex(json, charsmax(json),
        "{^"server_token^":^"%s^",^"admin_steam_id^":^"%s^",^"search_query^":^"%s^",^"punishment_type^":^"%s^",^"from_server^":true}",
        g_ServerToken, admin_steamid, escaped_query, BB_PunishmentNames[_:type]);

    BB_Log("Searching punishments: query=%s, type=%d, admin=%s", query, type, admin_steamid);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[2];
    user_data[0] = admin_id;
    user_data[1] = _:type;
    ezhttp_option_set_user_data(options, user_data, 2);

    ezhttp_post(url, "BB_OnSearchComplete", options);
}

/**
 * Получить список активных наказаний
 *
 * @param admin_id          ID админа который запросил
 * @param type              Тип наказания (опционально, -1 = все типы)
 */
stock BB_GetPunishmentsList(admin_id, BB_PunishmentType:type = BB_PunishmentType:-1) {
    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/punishments/api/list/", g_ApiUrl);

    new json[256];
    if (type == BB_PunishmentType:-1) {
        formatex(json, charsmax(json), "{^"server_token^":^"%s^"}", g_ServerToken);
    } else {
        formatex(json, charsmax(json), "{^"server_token^":^"%s^",^"punishment_type^":^"%s^"}",
            g_ServerToken, BB_PunishmentNames[_:type]);
    }

    BB_Log("Getting punishments list (type: %d)", type);

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    new user_data[2];
    user_data[0] = admin_id;
    user_data[1] = _:type;
    ezhttp_option_set_user_data(options, user_data, 2);

    ezhttp_post(url, "BB_OnPunishmentsListComplete", options);
}

/*
 * Проверка токена
*/
stock BB_Heartbeat() {
    new url[BB_MAX_URL_LENGTH];
    formatex(url, charsmax(url), "%s/adminpanel/servers/api/heartbeat/", g_ApiUrl);

    new json[256];
    formatex(json, charsmax(json), "{^"server_token^":^"%s^"}", g_ServerToken);

    BB_Log("Sending heartbeat...");

    new EzHttpOptions:options = ezhttp_create_options();
    ezhttp_option_set_timeout(options, BB_HTTP_TIMEOUT);
    ezhttp_option_set_header(options, "Content-Type", "application/json");
    ezhttp_option_set_body(options, json);

    ezhttp_post(url, "BB_OnHeartbeatComplete", options);
}

// callbacks
public BB_OnAdminCheckComplete(EzHttpRequest:request_id) {
    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Admin check failed: HTTP error %d", ezhttp_get_error_code(request_id));
        return;
    }

    new data[512];
    ezhttp_get_data(request_id, data, charsmax(data));

    new user_data[1];
    ezhttp_get_user_data(request_id, user_data);
    new id = user_data[0];

    if (!is_user_connected(id)) {
        return;
    }

    new JSON:root = json_parse(data);
    if (!json_is_object(root)) {
        BB_Log("Admin check: invalid JSON response");
        if (root != Invalid_JSON) json_free(root);
        return;
    }

    if (!json_object_has_value(root, "is_admin", JSONBoolean)) {
        new err[128];
        BB_JGetStr(root, "error", err, charsmax(err));
        BB_Log("Admin check error response: %s", err);
        json_free(root);
        return;
    }

    new bool:is_admin = json_object_get_bool(root, "is_admin");

    new flags[BB_MAX_FLAGS_LENGTH], group[BB_MAX_GROUP_LENGTH];
    BB_JGetStr(root, "flags", flags, charsmax(flags));
    BB_JGetStr(root, "group", group, charsmax(group));
    new immunity = BB_JGetInt(root, "immunity");

    json_free(root);

    g_AdminCache[id][Admin_IsValid] = true;
    g_AdminCache[id][Admin_IsAdmin] = is_admin;
    copy(g_AdminCache[id][Admin_Flags], BB_MAX_FLAGS_LENGTH - 1, flags);
    g_AdminCache[id][Admin_Immunity] = immunity;
    copy(g_AdminCache[id][Admin_Group], BB_MAX_GROUP_LENGTH - 1, group);

    BB_Log("Admin check complete for #%d: is_admin=%d, flags=%s, immunity=%d", id, is_admin, flags, immunity);

    ExecuteForward(g_ForwardAdminChecked, g_FwdReturn, id, is_admin, flags, immunity, group);
}

public BB_OnPunishmentsCheckComplete(EzHttpRequest:request_id) {
    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Punishments check failed: HTTP error %d", ezhttp_get_error_code(request_id));
        return;
    }

    static data[2048];
    ezhttp_get_data(request_id, data, charsmax(data));

    new user_data[1];
    ezhttp_get_user_data(request_id, user_data);
    new id = user_data[0];

    if (!is_user_connected(id)) {
        return;
    }

    new JSON:root = json_parse(data);
    if (!json_is_object(root)) {
        BB_Log("Punishments check: invalid JSON response");
        if (root != Invalid_JSON) json_free(root);
        return;
    }

    new bool:is_banned = BB_JGetBool(root, "banned");

    new ban_reason[BB_MAX_REASON_LENGTH];
    new ban_admin[64], ban_created[32], ban_expires[32];
    new ban_duration = 0, ban_remaining = 0;
    new bool:ban_permanent = false;

    new bool:has_gag = false, bool:has_mute = false;
    new gag_reason[BB_MAX_REASON_LENGTH], mute_reason[BB_MAX_REASON_LENGTH];
    new gag_expires[32], mute_expires[32];
    new gag_remaining_minutes = 0, mute_remaining_minutes = 0;

    new JSON:arr = json_object_get_value(root, "punishments");
    if (json_is_array(arr)) {
        new n = json_array_get_count(arr);
        for (new i = 0; i < n; i++) {
            new JSON:item = json_array_get_value(arr, i);

            new type_str[16];
            BB_JGetStr(item, "type", type_str, charsmax(type_str));

            if (equal(type_str, "ban")) {
                BB_JGetStr(item, "reason", ban_reason, charsmax(ban_reason));
                BB_JGetStr(item, "admin", ban_admin, charsmax(ban_admin));
                BB_JGetStr(item, "created_at", ban_created, charsmax(ban_created));
                BB_JGetStr(item, "expires_at", ban_expires, charsmax(ban_expires));
                ban_duration = BB_JGetInt(item, "duration");
                ban_remaining = BB_JGetInt(item, "remaining_minutes");
                ban_permanent = BB_JGetBool(item, "is_permanent");
            }
            else if (equal(type_str, "gag")) {
                has_gag = true;
                BB_JGetStr(item, "reason", gag_reason, charsmax(gag_reason));
                BB_JGetStr(item, "expires_at", gag_expires, charsmax(gag_expires));
                gag_remaining_minutes = BB_JGetInt(item, "remaining_minutes");
            }
            else if (equal(type_str, "mute")) {
                has_mute = true;
                BB_JGetStr(item, "reason", mute_reason, charsmax(mute_reason));
                BB_JGetStr(item, "expires_at", mute_expires, charsmax(mute_expires));
                mute_remaining_minutes = BB_JGetInt(item, "remaining_minutes");
            }

            if (item != Invalid_JSON) json_free(item);
        }
    }
    if (arr != Invalid_JSON) json_free(arr);
    json_free(root);

    BB_Log("Punishments check complete for #%d: banned=%d, gag=%d, mute=%d", id, is_banned, has_gag, has_mute);

    if (is_banned) {
        ExecuteForward(g_ForwardPunishmentsChecked, g_FwdReturn, id, true, ban_reason,
            ban_admin, ban_created, ban_expires, ban_duration, ban_remaining, ban_permanent);
    }
    else {
        ExecuteForward(g_ForwardPunishmentsChecked, g_FwdReturn, id, false, "",
            "", "", "", 0, 0, false);

        if (has_gag) {
            ExecuteForward(g_ForwardApplyPunishment, g_FwdReturn, id, BB_PUNISHMENT_GAG, gag_reason, gag_expires, gag_remaining_minutes);
        }
        if (has_mute) {
            ExecuteForward(g_ForwardApplyPunishment, g_FwdReturn, id, BB_PUNISHMENT_MUTE, mute_reason, mute_expires, mute_remaining_minutes);
        }
    }
}

public BB_OnPunishmentAddComplete(EzHttpRequest:request_id) {
    new user_data[3];
    ezhttp_get_user_data(request_id, user_data);
    new admin_id = user_data[0];
    new target_id = user_data[1];
    new BB_PunishmentType:type = any:user_data[2];

    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Add punishment failed: HTTP error %d", ezhttp_get_error_code(request_id));
        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "API connection error");
        }
        return;
    }

    static data[2048];
    ezhttp_get_data(request_id, data, charsmax(data));

    new JSON:root = json_parse(data);
    if (!json_is_object(root)) {
        BB_Log("Add punishment: invalid JSON response");
        if (root != Invalid_JSON) json_free(root);
        return;
    }

    if (BB_JGetBool(root, "success")) {
        new punishment_id = BB_JGetInt(root, "punishment_id");

        new expires_at[32], reason[BB_MAX_REASON_LENGTH];
        BB_JGetStr(root, "expires_at", expires_at, charsmax(expires_at));
        BB_JGetStr(root, "reason", reason, charsmax(reason));
        new remaining_minutes = BB_JGetInt(root, "remaining_minutes");

        json_free(root);

        BB_Log("Punishment added successfully: ID=%d, type=%s, expires=%s, remaining=%d min", punishment_id, BB_PunishmentNames[_:type], expires_at, remaining_minutes);

        ExecuteForward(g_ForwardPunishmentAdded, g_FwdReturn, admin_id, target_id, type, punishment_id, reason, expires_at);

        if (type == BB_PUNISHMENT_GAG || type == BB_PUNISHMENT_MUTE) {
            ExecuteForward(g_ForwardApplyPunishment, g_FwdReturn, target_id, type, reason, expires_at, remaining_minutes);
        }
    } else {
        new error[256];
        BB_JGetStr(root, "error", error, charsmax(error));
        json_free(root);

        BB_Log("Punishment add failed: %s", error);

        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "Error: %s", error);
        }
    }
}

public BB_OnPunishmentRemoveComplete(EzHttpRequest:request_id) {
    new user_data[2 + BB_MAX_STEAMID_LENGTH];
    ezhttp_get_user_data(request_id, user_data);
    new admin_id = user_data[0];
    new BB_PunishmentType:type = any:user_data[1];

    new target_steamid[BB_MAX_STEAMID_LENGTH];
    new si = 0;
    while (si < charsmax(target_steamid) && user_data[2 + si]) {
        target_steamid[si] = user_data[2 + si];
        si++;
    }
    target_steamid[si] = 0;

    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Remove punishment failed: HTTP error %d", ezhttp_get_error_code(request_id));
        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "API connection error");
        }
        return;
    }

    new data[1024];
    ezhttp_get_data(request_id, data, charsmax(data));

    new JSON:root = json_parse(data);
    if (!json_is_object(root)) {
        BB_Log("Remove punishment: invalid JSON response");
        if (root != Invalid_JSON) json_free(root);
        return;
    }

    if (BB_JGetBool(root, "success")) {
        new removed_count = BB_JGetInt(root, "removed_count");
        json_free(root);

        BB_Log("Punishment(s) removed: count=%d", removed_count);

        ExecuteForward(g_ForwardPunishmentRemoved, g_FwdReturn, admin_id, type, removed_count, target_steamid);

        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "Punishments removed: %d", removed_count);
        }
    } else {
        new error[256];
        BB_JGetStr(root, "error", error, charsmax(error));
        json_free(root);

        BB_Log("Punishment remove failed: %s", error);

        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "Error: %s", error);
        }
    }
}

public BB_OnPunishmentsListComplete(EzHttpRequest:request_id) {
    new user_data[2];
    ezhttp_get_user_data(request_id, user_data);
    new admin_id = user_data[0];

    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Punishments list failed: HTTP error %d", ezhttp_get_error_code(request_id));
        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "API connection error");
        }
        return;
    }

    static data[8192];
    ezhttp_get_data(request_id, data, charsmax(data));

    BB_ParsePunishmentList(admin_id, data);
}

public BB_OnSearchComplete(EzHttpRequest:request_id) {
    new user_data[2];
    ezhttp_get_user_data(request_id, user_data);
    new admin_id = user_data[0];

    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Search failed: HTTP error %d", ezhttp_get_error_code(request_id));
        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "API connection error");
        }
        return;
    }

    static data[8192];
    ezhttp_get_data(request_id, data, charsmax(data));

    BB_ParsePunishmentList(admin_id, data);
}

public BB_OnHeartbeatComplete(EzHttpRequest:request_id) {
    if (ezhttp_get_error_code(request_id) != EZH_OK) {
        BB_Log("Heartbeat failed: HTTP error %d", ezhttp_get_error_code(request_id));
        return;
    }

    new data[512];
    ezhttp_get_data(request_id, data, charsmax(data));

    new JSON:root = json_parse(data);
    if (json_is_object(root) && BB_JGetBool(root, "verified")) {
        new server_name[64];
        BB_JGetStr(root, "server_name", server_name, charsmax(server_name));
        BB_Log("Heartbeat successful! Server: %s", server_name);
    } else {
        BB_Log("Heartbeat failed: Invalid response");
    }

    if (root != Invalid_JSON) json_free(root);
}

// utils
stock BB_Log(const fmt[], any:...) {
    if (!get_pcvar_num(g_CvarDebug)) {
        return;
    }

    new message[512];
    vformat(message, charsmax(message), fmt, 2);

    log_amx("[BeautyBans] %s", message);
}

stock BB_Print(id, const fmt[], any:...) {
    new msg[192];
    vformat(msg, charsmax(msg), fmt, 3);

    client_print_color(id, print_team_blue, "^4%s^1 %s", g_Prefix, msg);
}

stock BB_JGetStr(const JSON:obj, const key[], out[], maxlen) {
    out[0] = 0;
    if (obj != Invalid_JSON && json_object_has_value(obj, key, JSONString)) {
        json_object_get_string(obj, key, out, maxlen);
    }
}

stock BB_JGetInt(const JSON:obj, const key[]) {
    if (obj != Invalid_JSON && json_object_has_value(obj, key, JSONNumber)) {
        return json_object_get_number(obj, key);
    }
    return 0;
}

stock bool:BB_JGetBool(const JSON:obj, const key[]) {
    if (obj != Invalid_JSON && json_object_has_value(obj, key, JSONBoolean)) {
        return json_object_get_bool(obj, key);
    }
    return false;
}

stock BB_PunishmentType:BB_TypeFromStr(const type_str[]) {
    if (equal(type_str, "gag")) return BB_PUNISHMENT_GAG;
    if (equal(type_str, "mute")) return BB_PUNISHMENT_MUTE;
    return BB_PUNISHMENT_BAN;
}

stock BB_ParsePunishmentList(admin_id, const data[]) {
    new JSON:root = json_parse(data);
    if (!json_is_object(root)) {
        BB_Log("List/search: invalid JSON response");
        if (root != Invalid_JSON) json_free(root);
        return;
    }

    if (!BB_JGetBool(root, "success")) {
        new error[256];
        BB_JGetStr(root, "error", error, charsmax(error));
        BB_Log("List/search failed: %s", error);

        if (admin_id > 0 && is_user_connected(admin_id)) {
            BB_Print(admin_id, "Error: %s", error);
        }
        json_free(root);
        return;
    }

    new count = BB_JGetInt(root, "count");
    BB_Log("List/search received: %d items", count);

    ExecuteForward(g_ForwardPunishmentsListStart, g_FwdReturn, admin_id, count);

    new JSON:arr = json_object_get_value(root, "punishments");
    if (json_is_array(arr)) {
        new n = json_array_get_count(arr);
        for (new i = 0; i < n; i++) {
            new JSON:item = json_array_get_value(arr, i);

            new type_str[16], steamid[64], name[64], reason[128], admin[64], expires_at[32];
            BB_JGetStr(item, "type", type_str, charsmax(type_str));
            BB_JGetStr(item, "target_steam_id", steamid, charsmax(steamid));
            BB_JGetStr(item, "target_name", name, charsmax(name));
            BB_JGetStr(item, "reason", reason, charsmax(reason));
            BB_JGetStr(item, "admin", admin, charsmax(admin));
            BB_JGetStr(item, "expires_at", expires_at, charsmax(expires_at));

            if (item != Invalid_JSON) json_free(item);

            if (!type_str[0] || !steamid[0]) continue;

            ExecuteForward(g_ForwardPunishmentItem, g_FwdReturn, admin_id, steamid, name, reason, admin, expires_at, BB_TypeFromStr(type_str));
        }
    }
    if (arr != Invalid_JSON) json_free(arr);
    json_free(root);

    ExecuteForward(g_ForwardPunishmentsListReady, g_FwdReturn, admin_id);
}

stock BB_JsonEscape(const input[], output[], maxlen) {
    new len = 0;
    for (new i = 0; input[i] && len < maxlen - 1; i++) {
        switch (input[i]) {
            case '"': {
                if (len < maxlen - 1) {
                    output[len++] = ' ';
                }
            }
            case '^'': {
                if (len < maxlen - 1) {
                    output[len++] = ' ';
                }
            }
            case 92: {
                if (len < maxlen - 2) {
                    output[len++] = 92;
                    output[len++] = 92;
                }
            }
            default: {
                output[len++] = input[i];
            }
        }
    }
    output[len] = 0;
}

/**
 * Принудительно сбросить кэш всех админов
 */
stock BB_ClearAllAdminCache() {
    for (new i = 1; i <= 32; i++) {
        BB_ClearAdminCache(i);
    }
    BB_Log("All admin cache cleared");
}

/**
 * Принудительно обновить права админа
 */
stock BB_ForceCheckAdmin(id) {
    BB_ClearAdminCache(id);
    BB_CheckAdmin(id);
}

stock bool:BB_GetCachedAdmin(id, &bool:is_admin, flags[], maxlen, &immunity, group[], maxlen2) {
    if (!g_AdminCache[id][Admin_IsValid]) {
        return false;
    }

    is_admin = g_AdminCache[id][Admin_IsAdmin];
    copy(flags, maxlen, g_AdminCache[id][Admin_Flags]);
    immunity = g_AdminCache[id][Admin_Immunity];
    copy(group, maxlen2, g_AdminCache[id][Admin_Group]);

    return true;
}

stock BB_ClearAdminCache(id) {
    g_AdminCache[id][Admin_IsValid] = false;
    g_AdminCache[id][Admin_IsAdmin] = false;
    g_AdminCache[id][Admin_Flags][0] = 0;
    g_AdminCache[id][Admin_Immunity] = 0;
    g_AdminCache[id][Admin_Group][0] = 0;
}

