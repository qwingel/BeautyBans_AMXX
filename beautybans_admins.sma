#include <amxmodx>
#include <amxmisc>
#include <beautybans>
#include <reapi>

#define PLUGIN "BeautyBans: Admins"
#define VERSION "beta 0.4"
#define AUTHOR "Antarktida"

#define TASK_REFRESH_CACHE 4000

new g_PlayerImmunity[33];
new g_GrantedFlags[33];

new g_CvarCacheMode;
new g_CvarCacheTTL;

public plugin_init() {
    register_plugin(PLUGIN, VERSION, AUTHOR);
    BB_Init();

    g_CvarCacheMode = create_cvar("bb_cache_mode", "0");
    g_CvarCacheTTL = create_cvar("bb_cache_ttl", "300");

    g_ForwardAdminChecked = CreateMultiForward("BB_OnAdminChecked", ET_IGNORE, FP_CELL, FP_CELL, FP_STRING, FP_CELL, FP_STRING);

    RegisterHookChain(RG_CSGameRules_RestartRound, "OnRoundStart", false);
}

public plugin_cfg() {
    server_cmd("exec addons/amxmodx/configs/beautybans/beautybans.cfg");
    server_cmd("exec addons/amxmodx/configs/beautybans/beautybans_admins.cfg");
    server_exec();
    BB_LoadConfig();

    ScheduleCacheRefresh();
}

ScheduleCacheRefresh() {
    remove_task(TASK_REFRESH_CACHE);

    new Float:ttl = float(get_pcvar_num(g_CvarCacheTTL));
    if (ttl < 1.0) ttl = 1.0;

    set_task(ttl, "TaskRefreshCache", TASK_REFRESH_CACHE);
}

RefreshAllAdmins() {
    new players[32], num;
    get_players(players, num);

    BB_Log("Cache refresh: re-checking %d players", num);

    for (new i = 0; i < num; i++) {
        BB_ForceCheckAdmin(players[i]);
    }
}

public TaskRefreshCache() {
    if (BB_CacheMode:get_pcvar_num(g_CvarCacheMode) == BB_CACHE_TIME) {
        RefreshAllAdmins();
    }

    ScheduleCacheRefresh();
}

public OnRoundStart() {
    if (BB_CacheMode:get_pcvar_num(g_CvarCacheMode) == BB_CACHE_ROUND) {
        RefreshAllAdmins();
    }
}

public client_putinserver(id) {
    BB_CheckAdmin(id);
}

public BB_OnAdminChecked(id, bool:is_admin, const flags[], immunity, const group[]) {
    if (!is_user_connected(id)) return;

    if (g_GrantedFlags[id]) {
        remove_user_flags(id, g_GrantedFlags[id]);
        g_GrantedFlags[id] = 0;
    }

    if (is_admin) {
        new admin_flags = read_flags(flags);
        set_user_flags(id, admin_flags);
        g_GrantedFlags[id] = admin_flags;
        g_PlayerImmunity[id] = immunity;
    } else {
        g_PlayerImmunity[id] = 0;
    }
}

public client_disconnected(id) {
    BB_ClearAdminCache(id);
    g_PlayerImmunity[id] = 0;
    g_GrantedFlags[id] = 0;
}
