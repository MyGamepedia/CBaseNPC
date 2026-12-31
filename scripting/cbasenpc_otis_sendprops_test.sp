#pragma semicolon 1
#pragma newdecls required

// Declares BOTH halves of CNPC_Otis. Initial process startup only; restart
// after schema/plugin changes. Remote clients need the identical runtime.
#define CBASENPC_BLACKMESA
#include <sourcemod>
#include <sdkhooks>
#include <cbasenpc>

#define OTIS_CLASSNAME        "npc_otis"
#define OTIS_BASE_CLASSNAME   "npc_human_security"
#define OTIS_SERVERCLASS      "CNPC_Otis"
#define OTIS_SENDTABLE        "DT_NPC_Otis"
#define OTIS_BASE_NETCLASS    "CAI_BaseNPC"
#define OTIS_MODEL            "models/humans/guard.mdl"

public Plugin myinfo =
{
    name = "CBaseNPC npc_otis SendProps test",
    author = "OpenAI / CBaseNPC test",
    description = "Paired Send/Recv tables, runtime classes and sidecar diagnostics",
    version = "1.0.0",
    url = ""
};

CEntityFactory g_OtisFactory;
CEntityFactoryClient g_OtisClientFactory;
ConVar g_AllowClientSpawn;
int g_ModelIndex;
int g_Created;
int g_Removed;
int g_Outputs;
int g_TimerTicks;

static const char g_SendFields[][] =
{
    "m_iOtisCounter", "m_iOtisSigned", "m_iOtisVarInt",
    "m_sOtisShort", "m_cOtisByte", "m_bOtisEnabled",
    "m_flOtisRatio", "m_flOtisCoord", "m_flOtisTime", "m_flOtisAngle",
    "m_vecOtisPosition", "m_vecOtisNormal", "m_vecOtisXY", "m_angOtisDebug",
    "m_iszOtisLabel", "m_clrOtisDebug", "m_hOtisTarget", "m_nOtisModelIndex",
    "m_iOtisSamples", "m_flOtisSamples", "m_vecOtisSamples",
    "m_iszOtisSamples", "m_hOtisSamples", "m_bOtisSamples"
};

static const int g_ArraySizes[] =
{
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 4, 3, 2, 2, 2, 4
};

public void OnPluginStart()
{
    LogMessage("[OTIS] ===== registering npc_otis =====");
    LogMessage("[OTIS] factory %s -> %s", OTIS_CLASSNAME, OTIS_BASE_CLASSNAME);
    LogMessage("[OTIS] network %s / %s -> %s", OTIS_SERVERCLASS, OTIS_SENDTABLE, OTIS_BASE_NETCLASS);
    LogMessage("[OTIS] WARNING: matching client RecvTable is mandatory for connected clients");

    g_AllowClientSpawn = CreateConVar("sm_cbasenpc_otis_allow_client_spawn", "0",
        "Allow npc_otis spawn with clients connected; requires matching client RecvTable.",
        FCVAR_NOTIFY, true, 0.0, true, 1.0);
    RegAdminCmd("sm_otis_spawn", Command_Spawn, ADMFLAG_ROOT,
        "Spawn npc_otis at aim point, or sm_otis_spawn <x> <y> <z>");
    RegAdminCmd("sm_otis_dump", Command_Dump, ADMFLAG_ROOT,
        "Dump npc_otis schema/values; optional entity index");
    RegAdminCmd("sm_otis_pulse", Command_Pulse, ADMFLAG_ROOT,
        "Invoke custom inputs/output; optional entity index");
    RegAdminCmd("sm_otis_remove", Command_Remove, ADMFLAG_ROOT,
        "Remove all npc_otis test entities");

    int before = CEntityFactory.GetNumInstalledFactories();
    g_OtisFactory = new CEntityFactory(OTIS_CLASSNAME, Otis_PostConstructor, Otis_OnRemove);
    g_OtisFactory.DeriveFromClass(OTIS_BASE_CLASSNAME);
    g_OtisFactory.DefineServerClass(OTIS_SERVERCLASS, OTIS_SENDTABLE, OTIS_BASE_NETCLASS);
    g_OtisFactory.BeginDataMapDesc("CNPC_Otis")
        .DefineIntField("m_iOtisCounter", 1, "otis_counter", true, 16,
            CBaseNPCSendProp_Unsigned | CBaseNPCSendProp_ChangesOften)
        .DefineIntField("m_iOtisSigned", 1, "otis_signed", true, 12)
        .DefineIntField("m_iOtisVarInt", 1, NULL_STRING, true, -1,
            CBaseNPCSendProp_Unsigned | CBaseNPCSendProp_VarInt)
        .DefineShortField("m_sOtisShort", 1, NULL_STRING, true, 16)
        .DefineCharField("m_cOtisByte", 1, NULL_STRING, true, 8)
        .DefineBoolField("m_bOtisEnabled", 1, "otis_enabled", true,
            CBaseNPCSendProp_ChangesOften)
        .DefineFloatField("m_flOtisRatio", 1, "otis_ratio", true, 12,
            CBaseNPCSendProp_ChangesOften, -100.0, 100.0)
        .DefineFloatField("m_flOtisCoord", 1, NULL_STRING, true, 32,
            CBaseNPCSendProp_Coord)
        .DefineTimeField("m_flOtisTime", 1, NULL_STRING, true,
            CBaseNPCSendProp_ChangesOften)
        .DefineAngleField("m_flOtisAngle", 1, NULL_STRING, true, 10,
            CBaseNPCSendProp_ChangesOften)
        .DefineVectorField("m_vecOtisPosition", 1, "otis_vector", true, 32,
            CBaseNPCSendProp_NoScale)
        .DefineVectorField("m_vecOtisNormal", 1, NULL_STRING, true, 32,
            CBaseNPCSendProp_Normal)
        .DefineVectorXYField("m_vecOtisXY", 1, NULL_STRING, true, 32,
            CBaseNPCSendProp_Coord)
        .DefineQAngleField("m_angOtisDebug", 1, NULL_STRING, true, 12,
            CBaseNPCSendProp_ChangesOften)
        .DefineStringField("m_iszOtisLabel", 1, "otis_label", true,
            CBASENPC_SENDPROP_MAX_STRING_LENGTH, CBaseNPCSendProp_ChangesOften)
        .DefineColorField("m_clrOtisDebug", 1, NULL_STRING, true,
            CBaseNPCSendProp_ChangesOften)
        .DefineEntityField("m_hOtisTarget", 1, true,
            CBaseNPCSendProp_ChangesOften)
        .DefineModelIndexField("m_nOtisModelIndex", 1, NULL_STRING, true,
            CBaseNPCSendProp_ChangesOften)
        .DefineIntField("m_iOtisSamples", 4, NULL_STRING, true, 8,
            CBaseNPCSendProp_Unsigned)
        .DefineFloatField("m_flOtisSamples", 3, NULL_STRING, true, 10,
            CBaseNPCSendProp_None, -32.0, 32.0)
        .DefineVectorField("m_vecOtisSamples", 2, NULL_STRING, true, 32,
            CBaseNPCSendProp_NoScale)
        .DefineStringField("m_iszOtisSamples", 2, NULL_STRING, true)
        .DefineEntityField("m_hOtisSamples", 2, true)
        .DefineBoolField("m_bOtisSamples", 4, NULL_STRING, true)
        .DefineIntField("m_iOtisDataOnly", 1, "otis_data_only")
        .DefineInputFunc("DebugDump", InputFuncValueType_Void, Input_DebugDump)
        .DefineInputFunc("DebugAddCounter", InputFuncValueType_Integer, Input_AddCounter)
        .DefineInputFunc("DebugSetLabel", InputFuncValueType_String, Input_SetLabel)
        .DefineInputFunc("DebugSetVector", InputFuncValueType_Vector, Input_SetVector)
        .DefineOutput("OnDebugPulse")
        .EndDataMapDesc();
    g_OtisFactory.Install();

    g_OtisClientFactory = new CEntityFactoryClient(OTIS_CLASSNAME, Otis_ClientPostConstructor, Otis_ClientOnRemove);
    g_OtisClientFactory.DefineClientClass(OTIS_SERVERCLASS, OTIS_SENDTABLE, OTIS_BASE_NETCLASS);
    g_OtisClientFactory.DeriveFromNetworkClass(OTIS_BASE_NETCLASS);
    g_OtisClientFactory.Install();

    LogMessage("[OTIS] installed=%d factories=%d->%d send-fields=%d",
        g_OtisFactory.IsInstalled, before, CEntityFactory.GetNumInstalledFactories(), sizeof(g_SendFields));
}

void Otis_ClientPostConstructor(int entity)
{
    LogMessage("[OTIS/CLIENT] PostConstructor ref=%d proper=0x%X; before initial decode",
        entity, CClientEntity(entity).GetHandleRef());
}

void Otis_ClientOnRemove(int entity)
{
    LogMessage("[OTIS/CLIENT] OnRemove ref=%d counter=%d; sidecar still accessible", entity,
        CClientEntity(entity).GetProp(Prop_Send, "m_iOtisCounter"));
}

public void OnAllPluginsLoaded()
{
    LogMessage("[OTIS] OnAllPluginsLoaded: declarations done; extension finalizes after this forward");
}

public void OnMapStart()
{
    g_ModelIndex = PrecacheModel(OTIS_MODEL, true);
    g_TimerTicks = 0;
    LogMessage("[OTIS] OnMapStart model-index=%d time=%.3f tick=%d",
        g_ModelIndex, GetGameTime(), GetGameTickCount());
    RequestFrame(Frame_VerifySchema);
    CreateTimer(1.0, Timer_UpdateOtis, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

public void OnPluginEnd()
{
    LogMessage("[OTIS] end: created=%d removed=%d outputs=%d", g_Created, g_Removed, g_Outputs);
    LogMessage("[OTIS] published network metadata survives plugin unload; restart the process");
}

public void OnEntityCreated(int entity, const char[] classname)
{
    if (StrEqual(classname, OTIS_CLASSNAME))
        LogMessage("[OTIS] SDKHooks OnEntityCreated entity=%d ref=%d", entity, EntIndexToEntRef(entity));
}

void Frame_VerifySchema(any data)
{
    int errors;
    LogMessage("[OTIS] ===== finalized schema lookup =====");
    for (int i = 0; i < sizeof(g_SendFields); i++)
    {
        PropFieldType type;
        int bits, local, array;
        int offset = FindSendPropInfo(OTIS_SERVERCLASS, g_SendFields[i], type, bits, local, array);
        bool ok = offset >= 0 && array == g_ArraySizes[i];
        if (!ok) errors++;
        LogMessage("[OTIS] [%02d] %-22s off=%d local=%d type=%d bits=%d array=%d/%d %s",
            i, g_SendFields[i], offset, local, view_as<int>(type), bits, array,
            g_ArraySizes[i], ok ? "OK" : "ERROR");
    }
    // m_iHealth is a datamap field in BMS, but it is not present in
    // DT_AI_BaseNPC.  Use a field that is actually inherited through the
    // baseclass SendTable chain to verify recursive lookup.
    int inherited = FindSendPropInfo(OTIS_SERVERCLASS, "m_nModelIndex");
    int dataOnly = FindSendPropInfo(OTIS_SERVERCLASS, "m_iOtisDataOnly");
    if (inherited < 0 || dataOnly != -1) errors++;
    LogMessage("[OTIS] inherited m_nModelIndex=%d; data-only send lookup=%d", inherited, dataOnly);
    if (errors) LogError("[OTIS] schema verification: %d errors", errors);
    else LogMessage("[OTIS] schema PASS: %d custom SendProps", sizeof(g_SendFields));
    ServerCommand("cbasenpc_dump_netclasses %s", OTIS_SERVERCLASS);
}

void Otis_PostConstructor(int entity)
{
    g_Created++;
    char classname[64], netclass[64];
    GetEntityClassname(entity, classname, sizeof(classname));
    bool hasNet = GetEntityNetClass(entity, netclass, sizeof(netclass));
    LogMessage("[OTIS] post-ctor #%d entity=%d ref=%d class=%s net=%s available=%d factory=%d",
        g_Created, entity, EntIndexToEntRef(entity), classname,
        hasNet ? netclass : "<none>", hasNet,
        CEntityFactory.GetFactoryOfEntity(entity) == g_OtisFactory);

    // Also makes map-created npc_otis safe to spawn without an explicit model key.
    DispatchKeyValue(entity, "model", OTIS_MODEL);

    SetEntProp(entity, Prop_Data, "m_iOtisCounter", 1);
    SetEntProp(entity, Prop_Data, "m_iOtisSigned", -123);
    SetEntProp(entity, Prop_Data, "m_iOtisVarInt", 123456);
    SetEntProp(entity, Prop_Data, "m_sOtisShort", -1234, 2);
    SetEntProp(entity, Prop_Data, "m_cOtisByte", -12, 1);
    SetEntProp(entity, Prop_Data, "m_bOtisEnabled", 1, 1);
    SetEntPropFloat(entity, Prop_Data, "m_flOtisRatio", 12.5);
    SetEntPropFloat(entity, Prop_Data, "m_flOtisCoord", 4096.25);
    SetEntPropFloat(entity, Prop_Data, "m_flOtisTime", GetGameTime());
    SetEntPropFloat(entity, Prop_Data, "m_flOtisAngle", 123.0);

    float position[3] = {128.0, -64.0, 32.0};
    float normal[3] = {0.0, 0.0, 1.0};
    float xy[3] = {1024.0, -512.0, 999.0}; // Z is omitted by VectorXY.
    float qangle[3] = {10.0, 220.0, 350.0};
    SetEntPropVector(entity, Prop_Data, "m_vecOtisPosition", position);
    SetEntPropVector(entity, Prop_Data, "m_vecOtisNormal", normal);
    SetEntPropVector(entity, Prop_Data, "m_vecOtisXY", xy);
    SetEntPropVector(entity, Prop_Data, "m_angOtisDebug", qangle);
    SetEntPropString(entity, Prop_Data, "m_iszOtisLabel", "post-constructor");
    SetEntProp(entity, Prop_Data, "m_clrOtisDebug", PackDataColor(10, 80, 170, 255));
    SetEntPropEnt(entity, Prop_Data, "m_hOtisTarget", -1);
    SetEntProp(entity, Prop_Data, "m_nOtisModelIndex", g_ModelIndex);
    SetEntProp(entity, Prop_Data, "m_iOtisDataOnly", 0x12345678);

    for (int i = 0; i < 4; i++)
    {
        SetEntProp(entity, Prop_Data, "m_iOtisSamples", 10 + i, 4, i);
        SetEntProp(entity, Prop_Data, "m_bOtisSamples", i & 1, 1, i);
    }
    for (int i = 0; i < 3; i++)
        SetEntPropFloat(entity, Prop_Data, "m_flOtisSamples", -5.0 + float(i) * 2.5, i);
    for (int i = 0; i < 2; i++)
    {
        float sample[3];
        sample[0] = float(i + 1);
        sample[1] = float(i + 2);
        sample[2] = float(i + 3);
        SetEntPropVector(entity, Prop_Data, "m_vecOtisSamples", sample, i);
        SetEntPropString(entity, Prop_Data, "m_iszOtisSamples", i ? "one" : "zero", i);
        SetEntPropEnt(entity, Prop_Data, "m_hOtisSamples", -1, i);
    }
    HookSingleEntityOutput(entity, "OnDebugPulse", Output_DebugPulse);
    CBaseEntity(entity).NetworkStateChanged();
    DumpOtis(entity, "post-constructor");
}

void Otis_OnRemove(int entity)
{
    g_Removed++;
    LogMessage("[OTIS] factory OnRemove #%d entity=%d ref=%d valid=%d",
        g_Removed, entity, EntIndexToEntRef(entity), IsValidEntity(entity));
}

void Input_DebugDump(int entity, int activator, int caller)
{
    LogMessage("[OTIS] input DebugDump entity=%d activator=%d caller=%d", entity, activator, caller);
    DumpOtis(entity, "DebugDump input");
}

void Input_AddCounter(int entity, int activator, int caller, int value)
{
    int old = GetEntProp(entity, Prop_Data, "m_iOtisCounter");
    SetEntProp(entity, Prop_Send, "m_iOtisCounter", old + value);
    SetEntPropFloat(entity, Prop_Send, "m_flOtisTime", GetGameTime());
    LogMessage("[OTIS] input DebugAddCounter entity=%d old=%d add=%d new=%d",
        entity, old, value, old + value);
    FireEntityOutput(entity, "OnDebugPulse", activator);
}

void Input_SetLabel(int entity, int activator, int caller, const char[] value)
{
    SetEntPropString(entity, Prop_Data, "m_iszOtisLabel", value);
    CBaseEntity(entity).NetworkStateChanged();
    LogMessage("[OTIS] input DebugSetLabel entity=%d value=\"%s\"", entity, value);
}

void Input_SetVector(int entity, int activator, int caller, const float value[3])
{
    SetEntPropVector(entity, Prop_Send, "m_vecOtisPosition", value);
    LogMessage("[OTIS] input DebugSetVector entity=%d value={%.2f %.2f %.2f}",
        entity, value[0], value[1], value[2]);
}

void Output_DebugPulse(const char[] output, int caller, int activator, float delay)
{
    g_Outputs++;
    LogMessage("[OTIS] output #%d %s caller=%d activator=%d delay=%.3f",
        g_Outputs, output, caller, activator, delay);
}

public Action Timer_UpdateOtis(Handle timer)
{
    g_TimerTicks++;
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, OTIS_CLASSNAME)) != -1)
    {
        int counter = GetEntProp(entity, Prop_Data, "m_iOtisCounter") + 1;
        float angle = GetEntPropFloat(entity, Prop_Data, "m_flOtisAngle") + 7.5;
        if (angle >= 360.0) angle -= 360.0;
        SetEntProp(entity, Prop_Send, "m_iOtisCounter", counter);
        SetEntPropFloat(entity, Prop_Send, "m_flOtisTime", GetGameTime());
        SetEntPropFloat(entity, Prop_Send, "m_flOtisAngle", angle);
        if ((g_TimerTicks % 5) == 0)
            LogMessage("[OTIS] timer entity=%d counter=%d angle=%.2f time=%.3f tick=%d",
                entity, counter, angle, GetGameTime(), GetGameTickCount());
    }
    return Plugin_Continue;
}

public Action Command_Spawn(int client, int args)
{
    if (HasClients() && !g_AllowClientSpawn.BoolValue)
    {
        ReplyToCommand(client, "[OTIS] Refused: clients need CNPC_Otis/DT_NPC_Otis RecvTables. Set sm_cbasenpc_otis_allow_client_spawn 1 only with a matching client mod.");
        return Plugin_Handled;
    }

    float origin[3], angles[3];
    if (args == 3)
    {
        origin[0] = GetCmdArgFloat(1);
        origin[1] = GetCmdArgFloat(2);
        origin[2] = GetCmdArgFloat(3);
    }
    else if (client > 0 && client <= MaxClients && IsClientInGame(client))
    {
        float eye[3], direction[3];
        GetClientEyePosition(client, eye);
        GetClientEyeAngles(client, angles);
        GetAngleVectors(angles, direction, NULL_VECTOR, NULL_VECTOR);
        for (int i = 0; i < 3; i++) origin[i] = eye[i] + direction[i] * 128.0;
    }
    else
    {
        ReplyToCommand(client, "[OTIS] Console usage: sm_otis_spawn <x> <y> <z>");
        return Plugin_Handled;
    }

    int entity = CreateEntityByName(OTIS_CLASSNAME);
    if (entity == -1)
    {
        ReplyToCommand(client, "[OTIS] creation failed; inspect finalization log and restart process");
        return Plugin_Handled;
    }

    DispatchKeyValue(entity, "targetname", "cbasenpc_otis_sendprops_test");
    DispatchKeyValue(entity, "model", OTIS_MODEL);
    DispatchKeyValueInt(entity, "otis_counter", 1001);
    DispatchKeyValueInt(entity, "otis_signed", -321);
    DispatchKeyValueInt(entity, "otis_enabled", 1);
    DispatchKeyValueFloat(entity, "otis_ratio", 42.25);
    DispatchKeyValue(entity, "otis_label", "keyvalue-before-spawn");
    DispatchKeyValueInt(entity, "otis_data_only", 777);
    float keyVector[3] = {11.0, 22.0, 33.0};
    DispatchKeyValueVector(entity, "otis_vector", keyVector);
    TeleportEntity(entity, origin, angles, NULL_VECTOR);
    bool spawned = DispatchSpawn(entity);
    ActivateEntity(entity);
    if (client > 0 && client <= MaxClients && IsClientInGame(client))
        SetEntPropEnt(entity, Prop_Send, "m_hOtisTarget", client);

    ReplyToCommand(client, "[OTIS] entity=%d ref=%d spawned=%d at {%.1f %.1f %.1f}",
        entity, EntIndexToEntRef(entity), spawned, origin[0], origin[1], origin[2]);
    DumpOtis(entity, "after DispatchSpawn/keyvalues");
    return Plugin_Handled;
}

public Action Command_Dump(int client, int args)
{
    int entity = ResolveOtis(args);
    if (entity == -1)
    {
        ReplyToCommand(client, "[OTIS] no valid npc_otis found");
        return Plugin_Handled;
    }
    DumpOtis(entity, "sm_otis_dump");
    ServerCommand("cbasenpc_dump_netclasses %s", OTIS_SERVERCLASS);
    ReplyToCommand(client, "[OTIS] dumped entity %d and %s to server log", entity, OTIS_SERVERCLASS);
    return Plugin_Handled;
}

public Action Command_Pulse(int client, int args)
{
    int entity = ResolveOtis(args);
    if (entity == -1)
    {
        ReplyToCommand(client, "[OTIS] no valid npc_otis found");
        return Plugin_Handled;
    }
    SetVariantInt(25);
    bool add = AcceptEntityInput(entity, "DebugAddCounter", client, client);
    SetVariantString("set through DebugSetLabel input");
    bool label = AcceptEntityInput(entity, "DebugSetLabel", client, client);
    float inputVector[3] = {44.0, 55.0, 66.0};
    SetVariantVector3D(inputVector);
    bool vector = AcceptEntityInput(entity, "DebugSetVector", client, client);
    bool dump = AcceptEntityInput(entity, "DebugDump", client, client);
    ReplyToCommand(client, "[OTIS] inputs: add=%d label=%d vector=%d dump=%d",
        add, label, vector, dump);
    return Plugin_Handled;
}

public Action Command_Remove(int client, int args)
{
    int removed;
    int entity = -1;
    while ((entity = FindEntityByClassname(entity, OTIS_CLASSNAME)) != -1)
    {
        RemoveEntity(entity);
        removed++;
    }
    ReplyToCommand(client, "[OTIS] requested removal of %d entities", removed);
    return Plugin_Handled;
}

int ResolveOtis(int args)
{
    if (args > 0)
    {
        int entity = GetCmdArgInt(1);
        if (entity > MaxClients && IsValidEntity(entity))
        {
            char classname[64];
            GetEntityClassname(entity, classname, sizeof(classname));
            if (StrEqual(classname, OTIS_CLASSNAME)) return entity;
        }
        return -1;
    }
    return FindEntityByClassname(-1, OTIS_CLASSNAME);
}

void DumpOtis(int entity, const char[] reason)
{
    if (entity <= MaxClients || !IsValidEntity(entity))
    {
        LogError("[OTIS] dump (%s): invalid entity %d", reason, entity);
        return;
    }

    char classname[64], netclass[64], label[256];
    GetEntityClassname(entity, classname, sizeof(classname));
    bool hasNet = GetEntityNetClass(entity, netclass, sizeof(netclass));
    LogMessage("[OTIS] ===== entity dump: %s =====", reason);
    LogMessage("[OTIS] index=%d ref=%d classname=%s netclass=%s factory=%d",
        entity, EntIndexToEntRef(entity), classname, hasNet ? netclass : "<none>",
        CEntityFactory.GetFactoryOfEntity(entity) == g_OtisFactory);

    int errors;
    for (int i = 0; i < sizeof(g_SendFields); i++)
    {
        PropFieldType sendType, dataType;
        int sendBits, sendLocal, sendArray, dataBits, dataLocal;
        int sendOffset = FindSendPropInfo(OTIS_SERVERCLASS, g_SendFields[i],
            sendType, sendBits, sendLocal, sendArray);
        int dataOffset = FindDataMapInfo(entity, g_SendFields[i], dataType, dataBits, dataLocal);
        bool ok = sendOffset >= 0 && dataOffset >= 0 && sendOffset == dataOffset
            && sendArray == g_ArraySizes[i];
        if (!ok) errors++;
        LogMessage("[OTIS] %-22s send=%d data=%d local=%d/%d type=%d/%d bits=%d array=%d %s",
            g_SendFields[i], sendOffset, dataOffset, sendLocal, dataLocal,
            view_as<int>(sendType), view_as<int>(dataType), sendBits, sendArray,
            ok ? "OK" : "ERROR");
    }

    GetEntPropString(entity, Prop_Send, "m_iszOtisLabel", label, sizeof(label));
    float vector[3], normal[3], xy[3], qangle[3];
    GetEntPropVector(entity, Prop_Send, "m_vecOtisPosition", vector);
    GetEntPropVector(entity, Prop_Send, "m_vecOtisNormal", normal);
    GetEntPropVector(entity, Prop_Send, "m_vecOtisXY", xy);
    GetEntPropVector(entity, Prop_Send, "m_angOtisDebug", qangle);

    LogMessage("[OTIS] ints counter=%d signed=%d varint=%d short=%d char=%d bool=%d model=%d target=%d dataOnly=0x%08x",
        GetEntProp(entity, Prop_Send, "m_iOtisCounter"),
        GetEntProp(entity, Prop_Send, "m_iOtisSigned"),
        GetEntProp(entity, Prop_Send, "m_iOtisVarInt"),
        GetEntProp(entity, Prop_Send, "m_sOtisShort", 2),
        GetEntProp(entity, Prop_Send, "m_cOtisByte", 1),
        GetEntProp(entity, Prop_Send, "m_bOtisEnabled", 1),
        GetEntProp(entity, Prop_Send, "m_nOtisModelIndex"),
        GetEntPropEnt(entity, Prop_Send, "m_hOtisTarget"),
        GetEntProp(entity, Prop_Data, "m_iOtisDataOnly"));
    LogMessage("[OTIS] floats ratio=%.4f coord=%.4f time=%.4f angle=%.4f label=\"%s\" color(data/send)=0x%08x/0x%08x",
        GetEntPropFloat(entity, Prop_Send, "m_flOtisRatio"),
        GetEntPropFloat(entity, Prop_Send, "m_flOtisCoord"),
        GetEntPropFloat(entity, Prop_Send, "m_flOtisTime"),
        GetEntPropFloat(entity, Prop_Send, "m_flOtisAngle"), label,
        GetEntProp(entity, Prop_Data, "m_clrOtisDebug"),
        GetEntProp(entity, Prop_Send, "m_clrOtisDebug"));
    LogMessage("[OTIS] vectors pos={%.2f %.2f %.2f} normal={%.2f %.2f %.2f}",
        vector[0], vector[1], vector[2], normal[0], normal[1], normal[2]);
    LogMessage("[OTIS] vectors XY={%.2f %.2f %.2f} qangle={%.2f %.2f %.2f}",
        xy[0], xy[1], xy[2], qangle[0], qangle[1], qangle[2]);

    LogMessage("[OTIS] array sizes int=%d float=%d vector=%d string=%d handle=%d bool=%d",
        GetEntPropArraySize(entity, Prop_Send, "m_iOtisSamples"),
        GetEntPropArraySize(entity, Prop_Send, "m_flOtisSamples"),
        GetEntPropArraySize(entity, Prop_Send, "m_vecOtisSamples"),
        GetEntPropArraySize(entity, Prop_Send, "m_iszOtisSamples"),
        GetEntPropArraySize(entity, Prop_Send, "m_hOtisSamples"),
        GetEntPropArraySize(entity, Prop_Send, "m_bOtisSamples"));
    for (int i = 0; i < 4; i++)
        LogMessage("[OTIS] array int/bool[%d]=%d/%d", i,
            GetEntProp(entity, Prop_Send, "m_iOtisSamples", 4, i),
            GetEntProp(entity, Prop_Send, "m_bOtisSamples", 1, i));
    for (int i = 0; i < 3; i++)
        LogMessage("[OTIS] array float[%d]=%.3f", i,
            GetEntPropFloat(entity, Prop_Send, "m_flOtisSamples", i));
    for (int i = 0; i < 2; i++)
    {
        float sample[3]; char text[128];
        GetEntPropVector(entity, Prop_Send, "m_vecOtisSamples", sample, i);
        GetEntPropString(entity, Prop_Send, "m_iszOtisSamples", text, sizeof(text), i);
        LogMessage("[OTIS] array[%d] vector={%.2f %.2f %.2f} string=\"%s\" handle=%d",
            i, sample[0], sample[1], sample[2], text,
            GetEntPropEnt(entity, Prop_Send, "m_hOtisSamples", i));
    }

    int modelIndexSend = FindSendPropInfo(OTIS_SERVERCLASS, "m_nModelIndex");
    int healthData = FindDataMapInfo(entity, "m_iHealth");
    LogMessage("[OTIS] inherited m_nModelIndex send=%d value=%d; data-only m_iHealth data=%d value=%d; custom errors=%d",
        modelIndexSend, GetEntProp(entity, Prop_Send, "m_nModelIndex"),
        healthData, GetEntProp(entity, Prop_Data, "m_iHealth"), errors);
}

bool HasClients()
{
    for (int client = 1; client <= MaxClients; client++)
        if (IsClientConnected(client)) return true;
    return false;
}

int PackDataColor(int red, int green, int blue, int alpha)
{
    // color32 memory order is r,g,b,a; the SendProxy intentionally emits RGBA.
    return red | (green << 8) | (blue << 16) | (alpha << 24);
}
