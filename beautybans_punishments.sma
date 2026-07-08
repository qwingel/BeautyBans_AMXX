#include <amxmodx>
#include <amxmisc>
#include <beautybans>
#include <reapi>

#define PLUGIN "BeautyBans: Punishments"
#define VERSION "beta 0.4"
#define AUTHOR "Antarktida"

#define ACCESS_BAN ADMIN_BAN
#define ACCESS_MUTE ADMIN_CHAT

#define TASK_REMOVE_GAG 1000
#define TASK_REMOVE_MUTE 2000
#define TASK_DROP_BANNED 3000

new g_CvarAppealUrl;
new g_BanDropMsg[33][128];

new g_BanReason[33][BB_MAX_REASON_LENGTH];
new g_BanAdmin[33][64];
new g_BanCreated[33][32];
new g_BanExpires[33][32];
new g_BanDuration[33];
new g_BanRemaining[33];
new bool:g_BanPermanent[33];

new bool:g_PlayerMuted[33];
new g_MuteExpire[33][32];

new bool:g_PlayerGagged[33];
new g_GagExpire[33][32];

new g_UnpunishMenu[33];
new BB_PunishmentType:g_UnpunishMenuType[33];
new g_DisabledItemCallback;


#define MAX_CACHED_PUNISHMENTS 31
enum _:CachedPunishment {
    Cached_SteamID[64],
    Cached_Name[64],
    Cached_Reason[128],
    Cached_Admin[64],
    Cached_ExpiresAt[32],
    BB_PunishmentType:Cached_Type
}
new g_CachedPunishments[MAX_CACHED_PUNISHMENTS][CachedPunishment];
new g_CachedCount;


#define MAX_MENU_ITEMS 20
enum _:MenuItem {
    Item_SteamID[64],
    Item_Name[64],
    Item_Reason[128],
    Item_Admin[64],
    Item_ExpiresAt[32],
    BB_PunishmentType:Item_Type
}
new g_MenuItems[33][MAX_MENU_ITEMS][MenuItem];
new g_MenuItemCount[33];
new bool:g_MenuPending[33];
new g_SelectedItem[33];


#define CONFIG_DIR "addons/amxmodx/configs/beautybans"
#define MAX_REASONS 32
#define MAX_TIMINGS 32
#define MAX_REASON_LEN 64

new g_BanReasons[MAX_REASONS][MAX_REASON_LEN];
new g_BanReasonCount;
new g_UnbanReasons[MAX_REASONS][MAX_REASON_LEN];
new g_UnbanReasonCount;
new g_TimingMins[MAX_TIMINGS];
new g_TimingLabels[MAX_TIMINGS][MAX_REASON_LEN];
new g_TimingCount;

enum {
    INPUT_NONE = 0,
    INPUT_SEARCH,
    INPUT_PUNISH_REASON,
    INPUT_UNPUNISH_REASON
}

new g_InputMode[33];
new g_PendingType[33];
new g_PendingTarget[33];
new g_PendingMinutes[33];                    
new g_PendingSteamId[33][BB_MAX_STEAMID_LENGTH];

public plugin_init() {
    register_plugin(PLUGIN, VERSION, AUTHOR);

    BB_Init();

    g_CvarAppealUrl = create_cvar("bb_appeal_url", "");

    g_ForwardPunishmentsChecked   = CreateMultiForward("BB_OnPunishmentsChecked", ET_IGNORE, FP_CELL, FP_CELL, FP_STRING, FP_STRING, FP_STRING, FP_STRING, FP_CELL, FP_CELL, FP_CELL);
    g_ForwardPunishmentAdded      = CreateMultiForward("BB_OnPunishmentAdded", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL, FP_CELL, FP_STRING, FP_STRING);
    g_ForwardPunishmentRemoved    = CreateMultiForward("BB_OnPunishmentRemoved", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL, FP_STRING);
    g_ForwardApplyPunishment      = CreateMultiForward("BB_OnApplyPunishment", ET_IGNORE, FP_CELL, FP_CELL, FP_STRING, FP_STRING, FP_CELL);
    g_ForwardPunishmentsListStart = CreateMultiForward("BB_OnPunishmentsListStart", ET_IGNORE, FP_CELL, FP_CELL);
    g_ForwardPunishmentItem       = CreateMultiForward("BB_OnPunishmentItem", ET_IGNORE, FP_CELL, FP_STRING, FP_STRING, FP_STRING, FP_STRING, FP_STRING, FP_CELL);
    g_ForwardPunishmentsListReady = CreateMultiForward("BB_OnPunishmentsListReady", ET_IGNORE, FP_CELL);

    register_clcmd("bb_kick", "CmdKick", ACCESS_BAN, "<name/#id> <reason>");
    register_clcmd("bb_kickmenu", "CmdKickMenu", ACCESS_BAN);

    register_clcmd("bb_ban", "CmdBan", ACCESS_BAN, "<name/#id> <minutes> <reason>");
    register_clcmd("bb_banmenu", "CmdBanMenu", ACCESS_BAN);
    register_clcmd("bb_unban", "CmdUnban", ACCESS_BAN, "<steamid>");
    register_clcmd("bb_unbanmenu", "CmdUnbanMenu", ACCESS_BAN);

    register_clcmd("bb_gag", "CmdGag", ACCESS_MUTE, "<name/#id> <minutes> <reason>");
    register_clcmd("bb_gagmenu", "CmdGagMenu", ACCESS_MUTE);
    register_clcmd("bb_ungag", "CmdUngag", ACCESS_MUTE, "<steamid>");
    register_clcmd("bb_ungagmenu", "CmdUngagMenu", ACCESS_MUTE);

    register_clcmd("bb_mute", "CmdMute", ACCESS_MUTE, "<name/#id> <minutes> <reason>");
    register_clcmd("bb_mutemenu", "CmdMuteMenu", ACCESS_MUTE);
    register_clcmd("bb_unmute", "CmdUnmute", ACCESS_MUTE, "<steamid>");
    register_clcmd("bb_unmutemenu", "CmdUnmuteMenu", ACCESS_MUTE);

    RegisterHookChain(RG_CSGameRules_CanPlayerHearPlayer, "CanPlayerHearPlayer", .post = false);

    register_clcmd("say", "BlockSay");
    register_clcmd("say_team", "BlockSay");

    for (new i = 1; i <= 32; i++) {
        g_UnpunishMenu[i] = -1;
    }

    g_DisabledItemCallback = menu_makecallback("MenuItemDisabled");
}

public MenuItemDisabled(id, menu, item) {
    return ITEM_DISABLED;
}

public plugin_cfg() {
    server_cmd("exec addons/amxmodx/configs/beautybans/beautybans.cfg");
    server_exec();
    BB_LoadConfig();

    LoadConfigs();
}

LoadConfigs() {
    new path[128];

    formatex(path, charsmax(path), "%s/ban_reasons.ini", CONFIG_DIR);
    g_BanReasonCount = LoadReasonFile(path, g_BanReasons, MAX_REASONS);

    formatex(path, charsmax(path), "%s/unban_reasons.ini", CONFIG_DIR);
    g_UnbanReasonCount = LoadReasonFile(path, g_UnbanReasons, MAX_REASONS);

    formatex(path, charsmax(path), "%s/timings.ini", CONFIG_DIR);
    LoadTimingFile(path);

    if (!g_BanReasonCount) {
        copy(g_BanReasons[g_BanReasonCount++], MAX_REASON_LEN - 1, "Rules violation");
    }
    if (!g_UnbanReasonCount) {
        copy(g_UnbanReasons[g_UnbanReasonCount++], MAX_REASON_LEN - 1, "Removed by admin");
    }
    if (!g_TimingCount) {
        g_TimingMins[g_TimingCount] = 0;
        copy(g_TimingLabels[g_TimingCount++], MAX_REASON_LEN - 1, "Permanent");
    }

    BB_Log("Configs loaded: %d ban reasons, %d unban reasons, %d timings",
        g_BanReasonCount, g_UnbanReasonCount, g_TimingCount);
}

LoadReasonFile(const path[], dest[][MAX_REASON_LEN], max_reasons) {
    new f = fopen(path, "rt");
    if (!f) {
        BB_Log("Config not found: %s", path);
        return 0;
    }

    new count = 0, line[256], token[MAX_REASON_LEN];
    while (!feof(f) && count < max_reasons) {
        fgets(f, line, charsmax(line));
        trim(line);

        if (!line[0] || line[0] == ';') continue;
        if (line[0] == '/' && line[1] == '/') continue;

        if (GetQuotedToken(line, 0, token, charsmax(token))) {
            copy(dest[count], MAX_REASON_LEN - 1, token);
            count++;
        }
    }

    fclose(f);
    return count;
}

LoadTimingFile(const path[]) {
    g_TimingCount = 0;

    new f = fopen(path, "rt");
    if (!f) {
        BB_Log("Config not found: %s", path);
        return;
    }

    new line[256], mins_s[16], label[MAX_REASON_LEN];
    while (!feof(f) && g_TimingCount < MAX_TIMINGS) {
        fgets(f, line, charsmax(line));
        trim(line);

        if (!line[0] || line[0] == ';') continue;
        if (line[0] == '/' && line[1] == '/') continue;

        if (GetQuotedToken(line, 0, mins_s, charsmax(mins_s)) && GetQuotedToken(line, 1, label, charsmax(label))) {
            g_TimingMins[g_TimingCount] = str_to_num(mins_s);
            copy(g_TimingLabels[g_TimingCount], MAX_REASON_LEN - 1, label);
            g_TimingCount++;
        }
    }

    fclose(f);
}

GetField(const src[], &pos, out[], maxlen) {
    new k = 0;
    while (src[pos] && src[pos] != ',') {
        if (k < maxlen - 1) out[k++] = src[pos];
        pos++;
    }
    out[k] = 0;
    if (src[pos] == ',') pos++;
}

GetQuotedToken(const line[], index, out[], maxlen) {
    new count = 0, i = 0, len = strlen(line);

    while (i < len) {
        if (line[i] == '"') {
            new j = i + 1, k = 0;
            while (j < len && line[j] != '"') {
                if (k < maxlen - 1) out[k++] = line[j];
                j++;
            }
            out[k] = 0;

            if (count == index) return 1;
            count++;
            i = j + 1;
        } else {
            i++;
        }
    }

    out[0] = 0;
    return 0;
}

public client_putinserver(id) {
    g_UnpunishMenu[id] = -1;
    BB_CheckPunishments(id);
}

public client_disconnected(id) {
    remove_task(TASK_REMOVE_GAG + id);
    remove_task(TASK_REMOVE_MUTE + id);
    remove_task(TASK_DROP_BANNED + id);
    remove_task(TASK_DROP_BANNED + id + 100);

    g_PlayerGagged[id] = false;
    g_GagExpire[id][0] = 0;

    g_PlayerMuted[id] = false;
    g_MuteExpire[id][0] = 0;

    g_InputMode[id] = INPUT_NONE;
    g_MenuPending[id] = false;
    g_MenuItemCount[id] = 0;

    if (g_UnpunishMenu[id] != -1) {
        menu_destroy(g_UnpunishMenu[id]);
        g_UnpunishMenu[id] = -1;
    }
}

public BB_OnPunishmentsChecked(id, bool:is_banned, const reason[], const admin[], const created_at[], const expires_at[], duration, remaining_minutes, bool:is_permanent) {
    if (!is_user_connected(id) || !is_banned) {
        return;
    }

    copy(g_BanReason[id], charsmax(g_BanReason[]), reason);
    copy(g_BanAdmin[id], charsmax(g_BanAdmin[]), admin);
    copy(g_BanCreated[id], charsmax(g_BanCreated[]), created_at);
    copy(g_BanExpires[id], charsmax(g_BanExpires[]), expires_at);
    g_BanDuration[id] = duration;
    g_BanRemaining[id] = remaining_minutes;
    g_BanPermanent[id] = is_permanent;

    if (reason[0]) {
        formatex(g_BanDropMsg[id], charsmax(g_BanDropMsg[]), "You are banned. Reason: %s", reason);
    } else {
        copy(g_BanDropMsg[id], charsmax(g_BanDropMsg[]), "You are banned");
    }

    set_task(2.5, "TaskDropBanned", TASK_DROP_BANNED + id);
}

public TaskDropBanned(taskid) {
    new id = taskid - TASK_DROP_BANNED;
    if (!is_user_connected(id)) {
        return;
    }

    PrintBanInfo(id, g_BanReason[id], g_BanAdmin[id], g_BanCreated[id], g_BanExpires[id],
        g_BanDuration[id], g_BanRemaining[id], g_BanPermanent[id]);

    set_task(0.3, "TaskActualDrop", TASK_DROP_BANNED + id + 100);
}

public TaskActualDrop(taskid) {
    new id = (taskid - 100) - TASK_DROP_BANNED;
    if (!is_user_connected(id)) {
        return;
    }
    rh_drop_client(id, g_BanDropMsg[id]);
}

PrintBanInfo(id, const reason[], const admin[], const created_at[], const expires_at[], duration, remaining_minutes, bool:is_permanent) {
    new name[32], ip[32], steamid[64], hostname[128], appeal[128];
    get_user_name(id, name, charsmax(name));
    get_user_ip(id, ip, charsmax(ip), 1);
    get_user_authid(id, steamid, charsmax(steamid));
    get_cvar_string("hostname", hostname, charsmax(hostname));
    get_pcvar_string(g_CvarAppealUrl, appeal, charsmax(appeal));

    new length_s[64], left_s[64], expire_s[64];
    if (is_permanent) {
        copy(length_s, charsmax(length_s), "Permanent");
        copy(left_s, charsmax(left_s), "Forever");
        copy(expire_s, charsmax(expire_s), "Never");
    } else {
        HumanizeMinutes(duration, length_s, charsmax(length_s));
        HumanizeMinutes(remaining_minutes, left_s, charsmax(left_s));
        copy(expire_s, charsmax(expire_s), expires_at[0] ? expires_at : "-");
    }

    client_print(id, print_console, "^n");
    client_print(id, print_console, "  +------------------------------------------------");
    client_print(id, print_console, "  |   B A N   N O T I C E");
    client_print(id, print_console, "  |   Server: %s", hostname);
    client_print(id, print_console, "  +------------------------------------------------");
    client_print(id, print_console, "  |  Player : %s", name);
    client_print(id, print_console, "  |  IP : %s", ip);
    client_print(id, print_console, "  |  Steamid : %s", steamid);
    client_print(id, print_console, "  |  Admin : %s", admin[0] ? admin : "Console");
    client_print(id, print_console, "  |  Reason : %s", reason[0] ? reason : "-");
    client_print(id, print_console, "  |  Date : %s", created_at[0] ? created_at : "-");
    client_print(id, print_console, "  |  Duration : %s", length_s);
    client_print(id, print_console, "  |  Time Left : %s", left_s);
    client_print(id, print_console, "  |  Expires : %s", expire_s);
    client_print(id, print_console, "  +-----------------------------------------------");
    if (appeal[0]) {
        client_print(id, print_console, "  |  appeal --> %s", appeal);
        client_print(id, print_console, "  +-----------------------------------------------");
    }
}

HumanizeMinutes(mins, out[], maxlen) {
    if (mins <= 0) {
        copy(out, maxlen, "less than a minute");
        return;
    }

    new days = mins / 1440;
    new hours = (mins % 1440) / 60;
    new m = mins % 60;

    new len = 0;
    out[0] = 0;
    if (days > 0)  len += formatex(out[len], maxlen - len, "%dd ", days);
    if (hours > 0) len += formatex(out[len], maxlen - len, "%dh ", hours);
    if (m > 0)     len += formatex(out[len], maxlen - len, "%dm", m);

    trim(out);
}

public BB_OnApplyPunishment(id, BB_PunishmentType:type, const reason[], const expires_at[], remaining_minutes) {
    if (!is_user_connected(id)) {
        return;
    }

    switch (type) {
        case BB_PUNISHMENT_GAG: {
            g_PlayerGagged[id] = true;
            copy(g_GagExpire[id], charsmax(g_GagExpire[]), expires_at);

            remove_task(TASK_REMOVE_GAG + id);

            if (remaining_minutes > 0) {
                set_task(float(remaining_minutes * 60), "TaskRemoveGag", TASK_REMOVE_GAG + id);
            }

            BB_Log("Applied GAG on #%d: reason=%s, expires=%s, remaining=%d min", id, reason, expires_at, remaining_minutes);
        }
        case BB_PUNISHMENT_MUTE: {
            g_PlayerMuted[id] = true;
            copy(g_MuteExpire[id], charsmax(g_MuteExpire[]), expires_at);

            remove_task(TASK_REMOVE_MUTE + id);

            if (remaining_minutes > 0) {
                set_task(float(remaining_minutes * 60), "TaskRemoveMute", TASK_REMOVE_MUTE + id);
            }

            BB_Log("Applied MUTE on #%d: reason=%s, expires=%s, remaining=%d min", id, reason, expires_at, remaining_minutes);
        }
    }
}

public CanPlayerHearPlayer(listener, sender) {
    if (g_PlayerMuted[sender]) {
        SetHookChainReturn(ATYPE_INTEGER, 0);
        return HC_SUPERCEDE;
    }
    return HC_CONTINUE;
}

public BlockSay(id) {
    switch (g_InputMode[id]) {
        case INPUT_SEARCH: {
            new query[64];
            read_args(query, charsmax(query));
            remove_quotes(query);
            trim(query);

            g_InputMode[id] = INPUT_NONE;

            if (query[0]) {
                BB_SearchPunishments(id, query, BB_PunishmentType:g_PendingType[id]);
            } else {
                BB_Print(id, "Enter search text");
            }
            return PLUGIN_HANDLED;
        }
        case INPUT_PUNISH_REASON: {
            new reason[128];
            read_args(reason, charsmax(reason));
            remove_quotes(reason);
            trim(reason);

            g_InputMode[id] = INPUT_NONE;

            if (!reason[0]) {
                BB_Print(id, "Reason cannot be empty");
                return PLUGIN_HANDLED;
            }

            new target = find_player("k", g_PendingTarget[id]);
            if (!target) {
                BB_Print(id, "Player disconnected");
                return PLUGIN_HANDLED;
            }

            BB_AddPunishment(id, target, BB_PunishmentType:g_PendingType[id], reason, g_PendingMinutes[id]);
            return PLUGIN_HANDLED;
        }
        case INPUT_UNPUNISH_REASON: {
            new reason[128];
            read_args(reason, charsmax(reason));
            remove_quotes(reason);
            trim(reason);

            g_InputMode[id] = INPUT_NONE;

            if (!reason[0]) {
                BB_Print(id, "Reason cannot be empty");
                return PLUGIN_HANDLED;
            }

            BB_RemovePunishment(id, g_PendingSteamId[id], BB_PunishmentType:g_PendingType[id], reason);
            return PLUGIN_HANDLED;
        }
    }

    if (g_PlayerGagged[id]) {
        BB_Print(id, "You cannot chat until %s", g_GagExpire[id]);
        return PLUGIN_HANDLED;
    }

    return PLUGIN_CONTINUE;
}

public CmdKick(id, level, cid) {
    if (!cmd_access(id, level, cid, 3)) {
        return PLUGIN_HANDLED;
    }

    new arg_target[32], arg_reason[128];
    read_argv(1, arg_target, charsmax(arg_target));
    read_argv(2, arg_reason, charsmax(arg_reason));

    new target = cmd_target(id, arg_target, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
    if (!target) {
        return PLUGIN_HANDLED;
    }

    new target_name[32], admin_name[32];
    get_user_name(target, target_name, charsmax(target_name));
    get_user_name(id, admin_name, charsmax(admin_name));

    new kick_msg[256];
    if (arg_reason[0]) {
        formatex(kick_msg, charsmax(kick_msg), "Kicked. Reason: %s", arg_reason);
    } else {
        formatex(kick_msg, charsmax(kick_msg), "Kicked by admin");
    }

    rh_drop_client(target, kick_msg);
    BB_Print(0, "^3%s^1 kicked ^3%s^1", admin_name, target_name);

    return PLUGIN_HANDLED;
}

public CmdKickMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    new title[64];
    formatex(title, charsmax(title), "\rSelect player (kick)");

    new menu = menu_create(title, "KickPlayerMenuHandler");
    menu_setprop(menu, MPROP_PERPAGE, 7);

    new players[32], pnum, tempid;
    new szName[32], szUserId[10];
    get_players(players, pnum, "h");

    for (new i = 0; i < pnum; i++) {
        tempid = players[i];

        if (tempid == id) {
            continue;
        }

        get_user_name(tempid, szName, charsmax(szName));
        formatex(szUserId, charsmax(szUserId), "%d", get_user_userid(tempid));

        menu_additem(menu, szName, szUserId, 0);
    }

    if (!pnum) {
        menu_additem(menu, "No players", "", ADMIN_ALL);
    }

    menu_display(id, menu, 0);
    return PLUGIN_HANDLED;
}

public KickPlayerMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new szData[16], szName[64];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    new userid = str_to_num(szData);
    new target = find_player("k", userid);

    if (!target) {
        BB_Print(id, "Player disconnected");
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new target_name[32], admin_name[32];
    get_user_name(target, target_name, charsmax(target_name));
    get_user_name(id, admin_name, charsmax(admin_name));

    rh_drop_client(target, "Kicked");
    BB_Print(0, "^3%s^1 kicked ^3%s^1", admin_name, target_name);

    menu_destroy(menu);
    return PLUGIN_HANDLED;
}

public CmdBan(id, level, cid) {
    if (!cmd_access(id, level, cid, 4)) {
        return PLUGIN_HANDLED;
    }

    new arg_target[32], arg_time[16], arg_reason[128];
    read_argv(1, arg_target, charsmax(arg_target));
    read_argv(2, arg_time, charsmax(arg_time));
    read_argv(3, arg_reason, charsmax(arg_reason));

    new target = cmd_target(id, arg_target, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
    if (!target) {
        return PLUGIN_HANDLED;
    }

    new minutes = str_to_num(arg_time);
    if (minutes < 0) {
        minutes = 0;
    }

    BB_AddPunishment(id, target, BB_PUNISHMENT_BAN, arg_reason, minutes);

    return PLUGIN_HANDLED;
}

public CmdBanMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowPlayerMenu(id, BB_PUNISHMENT_BAN);
    return PLUGIN_HANDLED;
}

public CmdUnban(id, level, cid) {
    if (!cmd_access(id, level, cid, 2)) {
        return PLUGIN_HANDLED;
    }

    new steamid[BB_MAX_STEAMID_LENGTH];
    read_argv(1, steamid, charsmax(steamid));

    BB_RemovePunishment(id, steamid, BB_PUNISHMENT_BAN);

    return PLUGIN_HANDLED;
}

public CmdUnbanMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowUnpunishInputMenu(id, BB_PUNISHMENT_BAN);
    return PLUGIN_HANDLED;
}

public CmdGag(id, level, cid) {
    if (!cmd_access(id, level, cid, 4)) {
        return PLUGIN_HANDLED;
    }

    new arg_target[32], arg_time[16], arg_reason[128];
    read_argv(1, arg_target, charsmax(arg_target));
    read_argv(2, arg_time, charsmax(arg_time));
    read_argv(3, arg_reason, charsmax(arg_reason));

    new target = cmd_target(id, arg_target, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
    if (!target) {
        return PLUGIN_HANDLED;
    }

    new minutes = str_to_num(arg_time);
    if (minutes < 0) {
        minutes = 0;
    }

    BB_AddPunishment(id, target, BB_PUNISHMENT_GAG, arg_reason, minutes);

    return PLUGIN_HANDLED;
}

public CmdGagMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowPlayerMenu(id, BB_PUNISHMENT_GAG);
    return PLUGIN_HANDLED;
}

public CmdUngag(id, level, cid) {
    if (!cmd_access(id, level, cid, 2)) {
        return PLUGIN_HANDLED;
    }

    new steamid[BB_MAX_STEAMID_LENGTH];
    read_argv(1, steamid, charsmax(steamid));

    BB_RemovePunishment(id, steamid, BB_PUNISHMENT_GAG);

    return PLUGIN_HANDLED;
}

public CmdUngagMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowUnpunishInputMenu(id, BB_PUNISHMENT_GAG);
    return PLUGIN_HANDLED;
}

public CmdMute(id, level, cid) {
    if (!cmd_access(id, level, cid, 4)) {
        return PLUGIN_HANDLED;
    }

    new arg_target[32], arg_time[16], arg_reason[128];
    read_argv(1, arg_target, charsmax(arg_target));
    read_argv(2, arg_time, charsmax(arg_time));
    read_argv(3, arg_reason, charsmax(arg_reason));

    new target = cmd_target(id, arg_target, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_ALLOW_SELF);
    if (!target) {
        return PLUGIN_HANDLED;
    }

    new minutes = str_to_num(arg_time);
    if (minutes < 0) {
        minutes = 0;
    }

    BB_AddPunishment(id, target, BB_PUNISHMENT_MUTE, arg_reason, minutes);

    return PLUGIN_HANDLED;
}

public CmdMuteMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowPlayerMenu(id, BB_PUNISHMENT_MUTE);
    return PLUGIN_HANDLED;
}

public CmdUnmute(id, level, cid) {
    if (!cmd_access(id, level, cid, 2)) {
        return PLUGIN_HANDLED;
    }

    new steamid[BB_MAX_STEAMID_LENGTH];
    read_argv(1, steamid, charsmax(steamid));

    BB_RemovePunishment(id, steamid, BB_PUNISHMENT_MUTE);

    return PLUGIN_HANDLED;
}

public CmdUnmuteMenu(id, level, cid) {
    if (!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    ShowUnpunishInputMenu(id, BB_PUNISHMENT_MUTE);
    return PLUGIN_HANDLED;
}

public BB_OnPunishmentAdded(admin_id, target_id, BB_PunishmentType:type, punishment_id, const reason[], const expires_at[]) {
    if (!is_user_connected(target_id)) {
        return;
    }

    new target_name[32], admin_name[32], target_steamid[64];
    get_user_name(target_id, target_name, charsmax(target_name));
    get_user_authid(target_id, target_steamid, charsmax(target_steamid));

    if (admin_id > 0 && is_user_connected(admin_id)) {
        get_user_name(admin_id, admin_name, charsmax(admin_name));
    } else {
        copy(admin_name, charsmax(admin_name), "Console");
    }

    if (g_CachedCount < MAX_CACHED_PUNISHMENTS) {
        copy(g_CachedPunishments[g_CachedCount][Cached_SteamID], 63, target_steamid);
        copy(g_CachedPunishments[g_CachedCount][Cached_Name], 63, target_name);
        copy(g_CachedPunishments[g_CachedCount][Cached_Reason], 127, reason[0] ? reason : "Server rules violation");
        copy(g_CachedPunishments[g_CachedCount][Cached_Admin], 63, admin_name);
        copy(g_CachedPunishments[g_CachedCount][Cached_ExpiresAt], 31, expires_at);
        g_CachedPunishments[g_CachedCount][Cached_Type] = type;
        g_CachedCount++;
    }

    switch (type) {
        case BB_PUNISHMENT_BAN: {
            rh_drop_client(target_id, "You are banned");
            BB_Print(0, "^3%s^1 banned ^3%s^1", admin_name, target_name);
        }
        case BB_PUNISHMENT_GAG: {
            BB_Print(0, "^3%s^1 gagged ^3%s^1", admin_name, target_name);
        }
        case BB_PUNISHMENT_MUTE: {
            BB_Print(0, "^3%s^1 muted ^3%s^1", admin_name, target_name);
        }
    }
}

public BB_OnPunishmentRemoved(admin_id, BB_PunishmentType:type, removed_count, const target_steamid[]) {
    if (removed_count <= 0 || !target_steamid[0]) {
        return;
    }

    RemoveFromCache(target_steamid, type);

    new target = FindPlayerBySteamId(target_steamid);
    if (target) {
        if (type == BB_PUNISHMENT_GAG || type == BB_PunishmentType:-1) {
            remove_task(TASK_REMOVE_GAG + target);
            g_PlayerGagged[target] = false;
            g_GagExpire[target][0] = 0;
        }
        if (type == BB_PUNISHMENT_MUTE || type == BB_PunishmentType:-1) {
            remove_task(TASK_REMOVE_MUTE + target);
            g_PlayerMuted[target] = false;
            g_MuteExpire[target][0] = 0;
        }
    }
}

FindPlayerBySteamId(const steamid[]) {
    new players[32], num;
    get_players(players, num);

    new auth[BB_MAX_STEAMID_LENGTH];
    for (new i = 0; i < num; i++) {
        get_user_authid(players[i], auth, charsmax(auth));
        if (equal(auth, steamid)) {
            return players[i];
        }
    }
    return 0;
}

RemoveFromCache(const steamid[], BB_PunishmentType:type) {
    new i = 0;
    while (i < g_CachedCount) {
        new bool:match = equal(g_CachedPunishments[i][Cached_SteamID], steamid)
            && (type == BB_PunishmentType:-1 || g_CachedPunishments[i][Cached_Type] == type);

        if (match) {
            g_CachedCount--;
            if (i != g_CachedCount) {
                copy(g_CachedPunishments[i][Cached_SteamID], 63, g_CachedPunishments[g_CachedCount][Cached_SteamID]);
                copy(g_CachedPunishments[i][Cached_Name], 63, g_CachedPunishments[g_CachedCount][Cached_Name]);
                copy(g_CachedPunishments[i][Cached_Reason], 127, g_CachedPunishments[g_CachedCount][Cached_Reason]);
                copy(g_CachedPunishments[i][Cached_Admin], 63, g_CachedPunishments[g_CachedCount][Cached_Admin]);
                copy(g_CachedPunishments[i][Cached_ExpiresAt], 31, g_CachedPunishments[g_CachedCount][Cached_ExpiresAt]);
                g_CachedPunishments[i][Cached_Type] = g_CachedPunishments[g_CachedCount][Cached_Type];
            }
        } else {
            i++;
        }
    }
}

public TaskRemoveGag(taskid) {
    new id = taskid - TASK_REMOVE_GAG;

    if (!is_user_connected(id)) {
        return;
    }

    g_PlayerGagged[id] = false;
    g_GagExpire[id][0] = 0;

    BB_Print(id, "Your gag has expired");
    BB_Log("GAG expired for #%d", id);
}

public TaskRemoveMute(taskid) {
    new id = taskid - TASK_REMOVE_MUTE;

    if (!is_user_connected(id)) {
        return;
    }

    g_PlayerMuted[id] = false;
    g_MuteExpire[id][0] = 0;

    BB_Print(id, "Your mute has expired");
    BB_Log("MUTE expired for #%d", id);
}

ShowPlayerMenu(id, BB_PunishmentType:type) {
    new title[64];
    formatex(title, charsmax(title), "\rSelect player (%s)", BB_PunishmentNames[_:type]);

    new menu = menu_create(title, "PlayerMenuHandler");

    menu_setprop(menu, MPROP_PERPAGE, 7);

    new players[32], pnum, tempid;
    new szName[32], szUserId[10];
    get_players(players, pnum, "h");

    for (new i = 0; i < pnum; i++) {
        tempid = players[i];

        if (tempid == id) {
            continue;
        }

        get_user_name(tempid, szName, charsmax(szName));
        formatex(szUserId, charsmax(szUserId), "%d,%d", get_user_userid(tempid), _:type);

        menu_additem(menu, szName, szUserId, 0);
    }

    if (!pnum) {
        menu_additem(menu, "No players", "", ADMIN_ALL);
    }

    menu_display(id, menu, 0);
}

public PlayerMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new szData[16], szName[64];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    new pos = 0, buf[16];
    GetField(szData, pos, buf, charsmax(buf));
    new userid = str_to_num(buf);
    GetField(szData, pos, buf, charsmax(buf));
    new BB_PunishmentType:type = BB_PunishmentType:str_to_num(buf);

    new target = find_player("k", userid);

    if (!target) {
        BB_Print(id, "Player disconnected");
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    menu_destroy(menu);
    ShowTimeMenu(id, target, type);

    return PLUGIN_HANDLED;
}

ShowTimeMenu(admin, target, BB_PunishmentType:type) {
    new title[64];
    formatex(title, charsmax(title), "\rSelect duration (%s)", BB_PunishmentNames[_:type]);

    new menu = menu_create(title, "TimeMenuHandler");

    new szData[32];
    formatex(szData, charsmax(szData), "%d,%d", get_user_userid(target), _:type);

    for (new i = 0; i < g_TimingCount; i++) {
        new szItem[64];
        formatex(szItem, charsmax(szItem), "%s,%d", szData, g_TimingMins[i]);
        menu_additem(menu, g_TimingLabels[i], szItem);
    }

    menu_display(admin, menu, 0);
}

public TimeMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new szData[32], szName[64];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    new pos = 0, buf[16];
    GetField(szData, pos, buf, charsmax(buf));
    new userid = str_to_num(buf);
    GetField(szData, pos, buf, charsmax(buf));
    new BB_PunishmentType:type = BB_PunishmentType:str_to_num(buf);
    GetField(szData, pos, buf, charsmax(buf));
    new minutes = str_to_num(buf);

    new target = find_player("k", userid);

    if (!target) {
        BB_Print(id, "Player disconnected");
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    menu_destroy(menu);
    ShowReasonMenu(id, target, type, minutes);

    return PLUGIN_HANDLED;
}

ShowReasonMenu(admin, target, BB_PunishmentType:type, minutes) {
    new title[64];
    formatex(title, charsmax(title), "\rSelect reason (%s)", BB_PunishmentNames[_:type]);

    new menu = menu_create(title, "ReasonMenuHandler");

    new szData[32];
    formatex(szData, charsmax(szData), "%d,%d,%d", get_user_userid(target), _:type, minutes);

    new szItem[128];

    formatex(szItem, charsmax(szItem), "%s,", szData);
    menu_additem(menu, "\yCustom reason", szItem);

    for (new i = 0; i < g_BanReasonCount; i++) {
        formatex(szItem, charsmax(szItem), "%s,%s", szData, g_BanReasons[i]);
        menu_additem(menu, g_BanReasons[i], szItem);
    }

    menu_display(admin, menu, 0);
}

public ReasonMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new szData[160], szName[64];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    new pos = 0, buf[16];
    GetField(szData, pos, buf, charsmax(buf));
    new userid = str_to_num(buf);
    GetField(szData, pos, buf, charsmax(buf));
    new BB_PunishmentType:type = BB_PunishmentType:str_to_num(buf);
    GetField(szData, pos, buf, charsmax(buf));
    new minutes = str_to_num(buf);

    new reason[128];
    copy(reason, charsmax(reason), szData[pos]);

    new target = find_player("k", userid);
    if (!target) {
        BB_Print(id, "Player disconnected");
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    menu_destroy(menu);

    if (!reason[0]) {
        g_InputMode[id] = INPUT_PUNISH_REASON;
        g_PendingType[id] = _:type;
        g_PendingTarget[id] = userid;
        g_PendingMinutes[id] = minutes;
        BB_Print(id, "Enter the reason in chat");
        return PLUGIN_HANDLED;
    }

    BB_AddPunishment(id, target, type, reason, minutes);
    return PLUGIN_HANDLED;
}

ShowUnpunishInputMenu(admin, BB_PunishmentType:type) {
    g_UnpunishMenuType[admin] = type;
    g_InputMode[admin] = INPUT_NONE;

    new count = 0;
    for (new i = 0; i < g_CachedCount && count < MAX_MENU_ITEMS; i++) {
        if (g_CachedPunishments[i][Cached_Type] == type) {
            copy(g_MenuItems[admin][count][Item_SteamID], 63, g_CachedPunishments[i][Cached_SteamID]);
            copy(g_MenuItems[admin][count][Item_Name], 63, g_CachedPunishments[i][Cached_Name]);
            copy(g_MenuItems[admin][count][Item_Reason], 127, g_CachedPunishments[i][Cached_Reason]);
            copy(g_MenuItems[admin][count][Item_Admin], 63, g_CachedPunishments[i][Cached_Admin]);
            copy(g_MenuItems[admin][count][Item_ExpiresAt], 31, g_CachedPunishments[i][Cached_ExpiresAt]);
            g_MenuItems[admin][count][Item_Type] = type;
            count++;
        }
    }
    g_MenuItemCount[admin] = count;

    BuildUnpunishMenu(admin);
}

BuildUnpunishMenu(admin) {
    new title[64];
    formatex(title, charsmax(title), "\rRemove %s (%d)", BB_PunishmentNames[_:g_UnpunishMenuType[admin]], g_MenuItemCount[admin]);

    if (g_UnpunishMenu[admin] != -1) {
        menu_destroy(g_UnpunishMenu[admin]);
    }

    g_UnpunishMenu[admin] = menu_create(title, "UnpunishMenuHandler");
    menu_setprop(g_UnpunishMenu[admin], MPROP_PERPAGE, 7);

    menu_additem(g_UnpunishMenu[admin], "\y[SEARCH BY NICK/STEAMID]", "search");

    for (new i = 0; i < g_MenuItemCount[admin]; i++) {
        new display[128], idx_data[8];
        formatex(display, charsmax(display), "%s - %s",
            g_MenuItems[admin][i][Item_Name],
            g_MenuItems[admin][i][Item_Reason]);
        formatex(idx_data, charsmax(idx_data), "%d", i);

        menu_additem(g_UnpunishMenu[admin], display, idx_data);
    }

    if (g_MenuItemCount[admin] == 0) {
        menu_additem(g_UnpunishMenu[admin], "\d(empty - use search)", "", 0, g_DisabledItemCallback);
    }

    menu_display(admin, g_UnpunishMenu[admin], 0);
}

public BB_OnPunishmentsListStart(admin_id, count) {
    if (!is_user_connected(admin_id)) {
        return;
    }

    if (count == 0) {
        BB_Print(admin_id, "No active punishments");
        return;
    }

    g_MenuItemCount[admin_id] = 0;
    g_MenuPending[admin_id] = true;
}

public BB_OnPunishmentItem(admin_id, const steamid[], const name[], const reason[], const admin[], const expires_at[], BB_PunishmentType:type) {
    if (!is_user_connected(admin_id) || !g_MenuPending[admin_id]) {
        return;
    }

    if (g_MenuItemCount[admin_id] < MAX_MENU_ITEMS) {
        new idx = g_MenuItemCount[admin_id];
        copy(g_MenuItems[admin_id][idx][Item_SteamID], 63, steamid);
        copy(g_MenuItems[admin_id][idx][Item_Name], 63, name);
        copy(g_MenuItems[admin_id][idx][Item_Reason], 127, reason);
        copy(g_MenuItems[admin_id][idx][Item_Admin], 63, admin);
        copy(g_MenuItems[admin_id][idx][Item_ExpiresAt], 31, expires_at);
        g_MenuItems[admin_id][idx][Item_Type] = type;
        g_MenuItemCount[admin_id]++;
    }
}

public BB_OnPunishmentsListReady(admin_id) {
    if (!is_user_connected(admin_id) || !g_MenuPending[admin_id]) {
        return;
    }

    g_MenuPending[admin_id] = false;

    BuildUnpunishMenu(admin_id);
}

public UnpunishMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        g_UnpunishMenu[id] = -1;
        g_InputMode[id] = INPUT_NONE;
        return PLUGIN_HANDLED;
    }

    new szData[96], szName[128];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    if (equal(szData, "search")) {
        menu_cancel(id);
        menu_destroy(menu);
        g_UnpunishMenu[id] = -1;

        g_InputMode[id] = INPUT_SEARCH;
        g_PendingType[id] = _:g_UnpunishMenuType[id];
        BB_Print(id, "Enter a nick or SteamID in chat to search");
        return PLUGIN_HANDLED;
    }

    if (!szData[0]) {
        return PLUGIN_HANDLED;
    }

    new index = str_to_num(szData);
    if (index < 0 || index >= g_MenuItemCount[id]) {
        return PLUGIN_HANDLED;
    }

    g_SelectedItem[id] = index;
    ShowPunishmentDetails(id, index);

    return PLUGIN_HANDLED;
}

ShowPunishmentDetails(admin, index) {
    new expires[32];
    if (g_MenuItems[admin][index][Item_ExpiresAt][0]) {
        copy(expires, charsmax(expires), g_MenuItems[admin][index][Item_ExpiresAt]);
    } else {
        copy(expires, charsmax(expires), "Permanent");
    }

    new issuer[64];
    if (g_MenuItems[admin][index][Item_Admin][0]) {
        copy(issuer, charsmax(issuer), g_MenuItems[admin][index][Item_Admin]);
    } else {
        copy(issuer, charsmax(issuer), "-");
    }

    new info[512];
    formatex(info, charsmax(info),
        "\rRemove punishment from^n\yNick: \d%s^n\d%s^n\yReason: \d%s^n\yBy: \d%s^n\yExpires: \d%s^n",
        g_MenuItems[admin][index][Item_Name],
        g_MenuItems[admin][index][Item_SteamID],
        g_MenuItems[admin][index][Item_Reason],
        issuer,
        expires);

    new menu = menu_create(info, "DetailsMenuHandler");
    menu_additem(menu, "Yes", "yes");
    menu_additem(menu, "Back", "back");

    menu_setprop(menu, MPROP_EXIT, MEXIT_NEVER);
    menu_display(admin, menu, 0);
}

public DetailsMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        if (g_UnpunishMenu[id] != -1) {
            menu_display(id, g_UnpunishMenu[id], 0);
        }
        return PLUGIN_HANDLED;
    }

    new szData[16], szName[32];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    menu_destroy(menu);

    if (equal(szData, "back")) {
        if (g_UnpunishMenu[id] != -1) {
            menu_display(id, g_UnpunishMenu[id], 0);
        }
        return PLUGIN_HANDLED;
    }

    new index = g_SelectedItem[id];
    if (index < 0 || index >= g_MenuItemCount[id]) {
        return PLUGIN_HANDLED;
    }

    ShowUnpunishReasonMenu(id, g_MenuItems[id][index][Item_SteamID], g_MenuItems[id][index][Item_Type]);
    return PLUGIN_HANDLED;
}

ShowUnpunishReasonMenu(admin, const steamid[], BB_PunishmentType:type) {
    if (g_UnpunishMenu[admin] != -1) {
        menu_destroy(g_UnpunishMenu[admin]);
        g_UnpunishMenu[admin] = -1;
    }

    new title[64];
    formatex(title, charsmax(title), "\rRemoval reason");

    new menu = menu_create(title, "UnpunishReasonMenuHandler");

    new szData[96];
    formatex(szData, charsmax(szData), "%s,%d", steamid, _:type);

    new szItem[160];

    formatex(szItem, charsmax(szItem), "%s,", szData);
    menu_additem(menu, "\yCustom reason", szItem);

    for (new i = 0; i < g_UnbanReasonCount; i++) {
        formatex(szItem, charsmax(szItem), "%s,%s", szData, g_UnbanReasons[i]);
        menu_additem(menu, g_UnbanReasons[i], szItem);
    }

    menu_display(admin, menu, 0);
}

public UnpunishReasonMenuHandler(id, menu, item) {
    if (item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    new szData[160], szName[64];
    new access, callback;
    menu_item_getinfo(menu, item, access, szData, charsmax(szData), szName, charsmax(szName), callback);

    new pos = 0, steamid[BB_MAX_STEAMID_LENGTH], buf[16];
    GetField(szData, pos, steamid, charsmax(steamid));
    GetField(szData, pos, buf, charsmax(buf));
    new BB_PunishmentType:type = BB_PunishmentType:str_to_num(buf);

    new reason[128];
    copy(reason, charsmax(reason), szData[pos]);

    menu_destroy(menu);

    if (!steamid[0]) {
        return PLUGIN_HANDLED;
    }

    if (!reason[0]) {
        g_InputMode[id] = INPUT_UNPUNISH_REASON;
        g_PendingType[id] = _:type;
        copy(g_PendingSteamId[id], charsmax(g_PendingSteamId[]), steamid);
        BB_Print(id, "Enter the removal reason in chat");
        return PLUGIN_HANDLED;
    }

    BB_Log("Unban request: steamid='%s', type=%d, reason='%s'", steamid, type, reason);
    BB_RemovePunishment(id, steamid, type, reason);
    return PLUGIN_HANDLED;
}
