#pragma semicolon 1
#pragma newdecls required

// INITIAL PROCESS STARTUP ONLY. See tests/KNIFE_NETWORK_TEST.md.
// Requires the accompanying weapon_knife.dmx on both server and client.
// Uses crowbar assets/behavior, not a new C++ weapon or prediction implementation.
#define CBASENPC_BLACKMESA
#include <sourcemod>
#include <sdktools>
#include <cbasenpc>

#define KNIFE "weapon_knife"
#define KNIFE_NET "CWeapon_Knife"
#define KNIFE_TABLE "DT_Weapon_Knife"
#define KNIFE_CHILD "weapon_knife_child"
#define CHILD_NET "CWeapon_KnifeChild"
#define CHILD_TABLE "DT_Weapon_KnifeChild"
#define CROWBAR_NET "CWeapon_Crowbar"
#define KNIFE_MODEL "models/weapons/w_crowbar.mdl"
#define ELEMENTS 3
#define KNIVES 2

enum FieldKind
{
    F_Int, F_Short, F_Char, F_Bool, F_Float, F_Time, F_Angle,
    F_Vector, F_VectorXY, F_QAngle, F_String, F_Color, F_Handle, F_Model,
    F_Count
};

static const char g_Fields[][] =
{
    "m_iKnifeInt", "m_sKnifeShort", "m_cKnifeChar", "m_bKnifeBool",
    "m_flKnifeFloat", "m_flKnifeTime", "m_flKnifeAngle", "m_vecKnifeVector",
    "m_vecKnifeXY", "m_angKnifeAngles", "m_iszKnifeString", "m_clrKnifeColor",
    "m_hKnifeEntity", "m_nKnifeModel"
};

enum struct KnifeRecord
{
    int serverRef;
    int clientRef;
    int constructors;
    int created;
    int removed;
    int destroyed;
    int revision;
}
KnifeRecord g_Knives[KNIVES];
CEntityFactory g_Factory;
CEntityFactory g_ChildFactory;
CEntityFactoryClient g_ClientFactory;
CEntityFactoryClient g_ChildClientFactory;
ArrayList g_StaleRefs;
ConVar g_Verbose;
int g_StockRef = -1;
int g_Model;
int g_Creating = -1;
int g_Passed, g_Failed, g_Phase;
bool g_Running, g_Hold;
float g_Deadline;
Handle g_Timer;

public Plugin myinfo =
{
    name = "CBaseNPC weapon_knife network integration test",
    author = "OpenAI / CBaseNPC",
    description = "All Send/Recv field kinds, arrays, identity, sidecars and lifecycle",
    version = "1.0.0",
    url = ""
};

public void OnPluginStart()
{
    g_StaleRefs = new ArrayList();
    g_Verbose = CreateConVar("sm_knife_test_verbose", "1",
        "Log every PASS and actual/expected field value; failures always logged.");
    RegAdminCmd("sm_knife_test", Command_Test, ADMFLAG_ROOT,
        "Run knife networking phases near a player; optional 'hold' leaves fixtures for manual tests.");
    RegAdminCmd("sm_knife_dump", Command_Dump, ADMFLAG_ROOT, "Dump all test identities and values.");
    RegAdminCmd("sm_knife_classname", Command_Classname, ADMFLAG_ROOT,
        "In hold mode, rename only the first knife and verify classname-only replication.");
    RegAdminCmd("sm_knife_remove", Command_Remove, ADMFLAG_ROOT, "Remove only this plugin's test entities.");
    RegAdminCmd("sm_knife_negative", Command_Negative, ADMFLAG_ROOT,
        "Expected native errors, one at a time: late | bounds | type | remove");

    for (int i; i < KNIVES; i++)
        g_Knives[i].serverRef = g_Knives[i].clientRef = -1;

    g_Factory = new CEntityFactory(KNIFE, ServerConstructor, ServerRemove);
    g_Factory.DeriveFromClass("weapon_crowbar");
    g_Factory.DefineServerClass(KNIFE_NET, KNIFE_TABLE, CROWBAR_NET);
    g_Factory.BeginDataMapDesc("CWeapon_Knife");
    for (int kind; kind < view_as<int>(F_Count); kind++)
    {
        DefineField(view_as<FieldKind>(kind), g_Fields[kind], 1);
        char array[64];
        Format(array, sizeof(array), "%sArray", g_Fields[kind]);
        DefineField(view_as<FieldKind>(kind), array, ELEMENTS);
    }
    g_Factory
        .DefineIntField("m_iKnifeSeed", 1, NULL_STRING, true)
        .DefineIntField("m_iKnifeRevision", 1, NULL_STRING, true)
        .DefineIntField("m_iKnifeUnsigned", 1, NULL_STRING, true, 32, CBaseNPCSendProp_Unsigned)
        .DefineIntField("m_iKnifeVarInt", 1, NULL_STRING, true, -1,
            CBaseNPCSendProp_Unsigned | CBaseNPCSendProp_VarInt)
        .DefineFloatField("m_flKnifeQuantized", 1, NULL_STRING, true, 12, 0, -100.0, 100.0)
        .DefineFloatField("m_flKnifeCoord", 1, NULL_STRING, true, 32, CBaseNPCSendProp_Coord)
        .DefineVectorField("m_vecKnifeNormal", 1, NULL_STRING, true, 32, CBaseNPCSendProp_Normal)
        .DefineStringField("m_iszKnifeBounded", 1, NULL_STRING, true, 16)
        .DefineIntField("m_iKnifeDataOnly")
        .EndDataMapDesc();
    g_Factory.Install();
    g_ClientFactory = new CEntityFactoryClient(KNIFE, ClientConstructor, ClientRemove);
    g_ClientFactory.DefineClientClass(KNIFE_NET, KNIFE_TABLE, CROWBAR_NET);
    g_ClientFactory.DeriveFromNetworkClass(CROWBAR_NET);
    g_ClientFactory.Install();
    // A second runtime class tests custom ancestry and two logical classes
    // sharing the same physical C_Weapon_Crowbar implementation.
    g_ChildFactory = new CEntityFactory(KNIFE_CHILD, ChildServerConstructor);
    g_ChildFactory.DeriveFromFactory(g_Factory);
    g_ChildFactory.DefineServerClass(CHILD_NET, CHILD_TABLE, KNIFE_NET);
    g_ChildFactory.BeginDataMapDesc("CWeapon_KnifeChild")
        .DefineIntField("m_iKnifeChildOnly", 1, NULL_STRING, true)
        .DefineFloatField("m_flKnifeChildOnly", 1, NULL_STRING, true, 32, CBaseNPCSendProp_NoScale)
        .EndDataMapDesc();
    g_ChildFactory.Install();
    g_ChildClientFactory = new CEntityFactoryClient(KNIFE_CHILD, ClientConstructor, ClientRemove);
    g_ChildClientFactory.DefineClientClass(CHILD_NET, CHILD_TABLE, KNIFE_NET);
    g_ChildClientFactory.DeriveFromNetworkClass(CROWBAR_NET);
    g_ChildClientFactory.Install();
    LogMessage("[KNIFE] Declared %s -> weapon_crowbar, %s/%s -> %s; 14 scalar + 14 array kinds.",
        KNIFE, KNIFE_NET, KNIFE_TABLE, CROWBAR_NET);
    LogMessage("[KNIFE] Client available=%d. Initial startup required; schema survives map changes.",
        CClientEntityManager.IsAvailable());
}

void DefineField(FieldKind kind, const char[] name, int count)
{
    switch (kind)
    {
        case F_Int:      g_Factory.DefineIntField(name, count, NULL_STRING, true, 32);
        case F_Short:    g_Factory.DefineShortField(name, count, NULL_STRING, true, 16);
        case F_Char:     g_Factory.DefineCharField(name, count, NULL_STRING, true, 8);
        case F_Bool:     g_Factory.DefineBoolField(name, count, NULL_STRING, true);
        case F_Float:    g_Factory.DefineFloatField(name, count, NULL_STRING, true, 32, CBaseNPCSendProp_NoScale);
        case F_Time:     g_Factory.DefineTimeField(name, count, NULL_STRING, true);
        case F_Angle:    g_Factory.DefineAngleField(name, count, NULL_STRING, true, 12);
        case F_Vector:   g_Factory.DefineVectorField(name, count, NULL_STRING, true);
        case F_VectorXY: g_Factory.DefineVectorXYField(name, count, NULL_STRING, true);
        case F_QAngle:   g_Factory.DefineQAngleField(name, count, NULL_STRING, true, 12);
        case F_String:   g_Factory.DefineStringField(name, count, NULL_STRING, true);
        case F_Color:    g_Factory.DefineColorField(name, count, NULL_STRING, true);
        case F_Handle:   g_Factory.DefineEntityField(name, count, true);
        case F_Model:    g_Factory.DefineModelIndexField(name, count, NULL_STRING, true);
    }
}

public void OnAllPluginsLoaded()
{
    LogMessage("[KNIFE] Plugin declarations complete. Extension's once-only schema commit follows.");
}
public void OnMapStart()
{
    g_Model = PrecacheModel(KNIFE_MODEL, true);
    LogMessage("[KNIFE] Map start model=%d, client=%d, tracked=%d. Run sm_knife_test after joining.",
        g_Model, CClientEntityManager.IsAvailable(), CClientEntityManager.GetCount());
    RequestFrame(CheckStaleRefs);
}
public void OnMapEnd()
{
    g_Running = false;
    g_Timer = null; // TIMER_FLAG_NO_MAPCHANGE handles are destroyed by SourceMod.
    LogMessage("[KNIFE] Map end: PASS=%d FAIL=%d; published schema must survive this transition.", g_Passed, g_Failed);
}
public void OnPluginEnd()
{
    LogMessage("[KNIFE] Plugin unloading: metadata retained, callbacks detached; restart before reloading.");
}

void Check(bool ok, const char[] format, any ...)
{
    char message[768];
    VFormat(message, sizeof(message), format, 3);
    if (ok)
    {
        g_Passed++;
        if (g_Verbose.BoolValue) LogMessage("[KNIFE] PASS %s", message);
    }
    else
    {
        g_Failed++;
        LogError("[KNIFE] FAIL %s", message);
    }
}
void CheckStaleRefs(any unused)
{
    if (!CClientEntityManager.IsAvailable()) return;
    for (int i; i < g_StaleRefs.Length; i++)
        Check(!CClientEntity(g_StaleRefs.Get(i)).IsValid(),
            "stale proper client ref 0x%X must not resolve", g_StaleRefs.Get(i));
}
int ServerEntity(int slot) { return EntRefToEntIndex(g_Knives[slot].serverRef); }
int SlotForIndex(int index)
{
    for (int i; i < KNIVES; i++) if (ServerEntity(i) == index && index != -1) return i;
    return -1;
}
int SlotForClientRef(int ref)
{
    for (int i; i < KNIVES; i++) if (g_Knives[i].clientRef == ref && ref != -1) return i;
    return -1;
}

void ServerConstructor(int entity)
{
    LogMessage("[KNIFE/SERVER] constructor ent=%d proper=0x%X slot=%d", entity, EntIndexToEntRef(entity), g_Creating);
    if (g_Creating < 0) return; // Map-created knives are valid, but not owned by this test run.
    g_Knives[g_Creating].serverRef = EntIndexToEntRef(entity);
    WritePattern(g_Creating, 1);
}
void ServerRemove(int entity)
{
    LogMessage("[KNIFE/SERVER] OnRemove ent=%d proper=0x%X", entity, EntIndexToEntRef(entity));
}
void ChildServerConstructor(int entity)
{
    LogMessage("[KNIFE/SERVER] child constructor ent=%d proper=0x%X slot=%d", entity, EntIndexToEntRef(entity), g_Creating);
    if (g_Creating < 0) return;
    g_Knives[g_Creating].serverRef = EntIndexToEntRef(entity);
    WritePattern(g_Creating, 1);
}
void ClientConstructor(int ref)
{
    CClientEntity client = CClientEntity(ref);
    int slot = SlotForIndex(client.GetEntIndex());
    LogMessage("[KNIFE/CLIENT] constructor ref=%d proper=0x%X slot=%d; PRE-DECODE", ref, client.GetHandleRef(), slot);
    if (slot == -1) return;
    g_Knives[slot].clientRef = client.GetHandleRef();
    g_Knives[slot].constructors++;
    char cls[96];
    client.GetNetworkClass(cls, sizeof(cls));
    Check(StrEqual(cls, slot == 1 ? CHILD_NET : KNIFE_NET), "runtime identity already active in client constructor: %s", cls);
    Check(client.GetProp(Prop_Send, "m_iKnifeRevision") == 0, "sidecar zeroed BEFORE decode");
    Check(client.GetPropEntity(Prop_Send, "m_hKnifeEntity") == -1, "sidecar EHandle initially invalid");
}
public void OnEntityCreatedClient(int ref, const char[] classname, Address address)
{
    CClientEntity client = CClientEntity(ref);
    int slot = SlotForClientRef(client.GetHandleRef());
    if (slot == -1) return;
    g_Knives[slot].created++;
    LogMessage("[KNIFE/CLIENT] public creation slot=%d ref=%d classname=%s; POST-DECODE", slot, ref, classname);
    Check(StrEqual(classname, slot == 1 ? KNIFE_CHILD : KNIFE), "public creation has replicated classname=%s", classname);
    Check(client.GetProp(Prop_Send, "m_iKnifeRevision") == 1, "initial fields decoded before public creation");
    DumpIdentity(client);
}
void ClientRemove(int ref)
{
    CClientEntity client = CClientEntity(ref);
    int proper = client.GetHandleRef();
    int slot = SlotForClientRef(proper);
    LogMessage("[KNIFE/CLIENT] OnRemove ref=%d proper=0x%X slot=%d", ref, proper, slot);
    if (slot == -1) return;
    g_Knives[slot].removed++;
    Check(client.HasProp(Prop_Send, "m_iKnifeRevision"), "sidecar metadata accessible during OnRemove");
    Check(client.GetProp(Prop_Send, "m_iKnifeRevision") == g_Knives[slot].revision,
        "last decoded revision accessible during OnRemove");
    Check(g_Knives[slot].removed == 1, "OnRemove delivered exactly once");
}
public void OnEntityDestroyedClient(int ref)
{
    int proper = CClientEntity(ref).GetHandleRef();
    int slot = SlotForClientRef(proper);
    if (slot == -1) return;
    g_Knives[slot].destroyed++;
    g_StaleRefs.Push(proper);
    Check(g_Knives[slot].destroyed == 1, "generic destruction delivered exactly once slot=%d", slot);
    LogMessage("[KNIFE/CLIENT] destroyed slot=%d proper=0x%X", slot, proper);
    RequestFrame(CheckStaleRefs);
}

int PatternBase(int slot, int revision, int element) { return (slot + 1) * 10 + revision * 3 + element; }
int IntegerValue(FieldKind kind, int base)
{
    switch (kind)
    {
        case F_Int: return -100000 - base;
        case F_Short: return -1200 - base * 3;
        case F_Char: return -32 - base % 60;
        case F_Bool: return base % 2;
        case F_Color: return 0xEFA45600 | (base & 255);
        case F_Model: return g_Model;
    }
    return 0;
}
int FieldSize(FieldKind kind)
{
    if (kind == F_Short) return 2;
    if (kind == F_Char || kind == F_Bool) return 1;
    return 4;
}
float FloatValue(FieldKind kind, int base)
{
    if (kind == F_Time) return 125.0 + float(base) * 0.125;
    if (kind == F_Angle) return float((base * 17) % 360) + 0.5;
    return -12.0 + float(base) * 0.125;
}
void VectorValue(FieldKind kind, int base, float result[3], bool receive)
{
    if (kind == F_QAngle)
    {
        result[0] = float(base * 5 % 360) + 0.5;
        result[1] = float(base * 11 % 360) + 0.25;
        result[2] = float(base * 19 % 360) + 0.75;
    }
    else
    {
        result[0] = float(base) + 0.125;
        result[1] = -float(base) - 0.25;
        result[2] = kind == F_VectorXY ? (receive ? 0.0 : 999.0) : float(base) * 0.5;
    }
}
void StringValue(int slot, int revision, int element, char[] result, int length)
{
    if (revision == 3 && element == 0) result[0] = '\0';
    else Format(result, length, "knife s%d r%d e%d", slot + 1, revision, element);
}
int HandleTarget(int slot, int revision, int element)
{
    if (revision == 3 || element == 2) return -1;
    if (element == 1) return EntRefToEntIndex(g_StockRef);
    return ServerEntity(slot);
}
void WritePattern(int slot, int revision)
{
    int entity = ServerEntity(slot);
    g_Knives[slot].revision = revision;
    for (int k; k < view_as<int>(F_Count); k++)
    {
        FieldKind kind = view_as<FieldKind>(k);
        for (int shape; shape < 2; shape++)
        {
            char name[64];
            Format(name, sizeof(name), "%s%s", g_Fields[k], shape ? "Array" : "");
            for (int e; e < (shape ? ELEMENTS : 1); e++)
            {
                int base = PatternBase(slot, revision, e);
                switch (kind)
                {
                    case F_Float, F_Time, F_Angle:
                        SetEntPropFloat(entity, Prop_Data, name, FloatValue(kind, base), e);
                    case F_Vector, F_VectorXY, F_QAngle:
                    {
                        float v[3]; VectorValue(kind, base, v, false);
                        SetEntPropVector(entity, Prop_Data, name, v, e);
                    }
                    case F_String:
                    {
                        char value[64]; StringValue(slot, revision, e, value, sizeof(value));
                        SetEntPropString(entity, Prop_Data, name, value, e);
                    }
                    case F_Handle: SetEntPropEnt(entity, Prop_Data, name, HandleTarget(slot, revision, e), e);
                    default: SetEntProp(entity, Prop_Data, name, IntegerValue(kind, base), FieldSize(kind), e);
                }
            }
        }
    }
    int base = PatternBase(slot, revision, 0);
    SetEntProp(entity, Prop_Data, "m_iKnifeSeed", slot + 1);
    SetEntProp(entity, Prop_Data, "m_iKnifeUnsigned", 0xFEDCBA00 | base);
    SetEntProp(entity, Prop_Data, "m_iKnifeVarInt", 120000 + base);
    SetEntPropFloat(entity, Prop_Data, "m_flKnifeQuantized", -10.0 + float(base) * 0.3);
    SetEntPropFloat(entity, Prop_Data, "m_flKnifeCoord", 4096.25 + float(base));
    float normal[3] = {0.6, 0.8, 0.0};
    SetEntPropVector(entity, Prop_Data, "m_vecKnifeNormal", normal);
    SetEntPropString(entity, Prop_Data, "m_iszKnifeBounded", "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ");
    SetEntProp(entity, Prop_Data, "m_iKnifeDataOnly", 0x12345678);
    if (slot == 1 && HasEntProp(entity, Prop_Data, "m_iKnifeChildOnly"))
    {
        SetEntProp(entity, Prop_Data, "m_iKnifeChildOnly", 7000 + revision);
        SetEntPropFloat(entity, Prop_Data, "m_flKnifeChildOnly", float(revision) + 0.25);
    }
    // Revision is a test marker, not a general network transaction primitive.
    SetEntProp(entity, Prop_Data, "m_iKnifeRevision", revision);
    CBaseEntity(entity).NetworkStateChanged();
    LogMessage("[KNIFE/SERVER] dirty slot=%d ent=%d seed=%d revision=%d", slot, entity, slot + 1, revision);
}

void DumpIdentity(CClientEntity entity)
{
    int index, bytes;
    bool runtime;
    char network[96], map[96], local[96], received[512], effective[512], table[96], physical[96];
    entity.GetClassnameDiagnostics(index, network, sizeof(network), map, sizeof(map),
        local, sizeof(local), received, sizeof(received), effective, sizeof(effective));
    entity.GetRuntimeDiagnostics(runtime, bytes, table, sizeof(table), physical, sizeof(physical));
    LogMessage("[KNIFE/IDENTITY] ref=%d proper=0x%X index=%d net=%s map=%s local=%s replicated=%s effective=%s",
        entity.GetRef(), entity.GetHandleRef(), index, network, map, local, received, effective);
    LogMessage("[KNIFE/RUNTIME] custom=%d sidecar=%d table=%s physical=%s", runtime, bytes, table, physical);
}

void VerifyKnife(int slot)
{
    CClientEntity client = CClientEntity(g_Knives[slot].clientRef);
    int revision = g_Knives[slot].revision;
    DumpIdentity(client);
    char network[96], classname[128], table[96], physical[96];
    int bytes;
    bool runtime;
    client.GetNetworkClass(network, sizeof(network));
    client.GetClassname(classname, sizeof(classname));
    client.GetRuntimeDiagnostics(runtime, bytes, table, sizeof(table), physical, sizeof(physical));
    Check(runtime && bytes > 0 && StrEqual(table, slot == 1 ? CHILD_TABLE : KNIFE_TABLE) && StrEqual(physical, CROWBAR_NET),
        "slot=%d custom schema/sidecar=%d physical=%s", slot, bytes, physical);
    Check(StrEqual(network, slot == 1 ? CHILD_NET : KNIFE_NET), "slot=%d runtime GetClientClass=%s", slot, network);
    Check(StrEqual(classname, slot == 1 ? KNIFE_CHILD : (revision == 2 ? "weapon_knife_renamed" : KNIFE)),
        "slot=%d revision=%d authoritative replicated classname=%s", slot, revision, classname);
    Check(client.GetProp(Prop_Send, "m_iKnifeSeed") == slot + 1, "per-instance storage seed slot=%d", slot);
    Check(!client.HasProp(Prop_Send, "m_iKnifeDataOnly"), "data-only field is not a RecvProp");
    Check(client.HasProp(Prop_Send, "m_nModelIndex") && client.GetRecvPropOffset("m_nModelIndex", true) >= 0,
        "stock inherited property retains real physical offset");
    Check(client.GetProp(Prop_Send, "m_nModelIndex") == GetEntProp(ServerEntity(slot), Prop_Send, "m_nModelIndex"),
        "stock inherited model still decodes into physical entity");
    Check(g_Knives[slot].constructors == 1 && g_Knives[slot].created == 1, "one constructor and post-decode forward slot=%d", slot);
    if (slot == 1)
    {
        Check(client.GetProp(Prop_Send, "m_iKnifeChildOnly") == 7000 + revision, "custom child int decoded after parent prefix");
        Check(client.GetPropFloat(Prop_Send, "m_flKnifeChildOnly") == float(revision) + 0.25, "custom child float decoded");
        Check(client.GetRecvPropOffset("m_iKnifeChildOnly", true) == -1, "child field has sidecar sentinel");
    }
    else Check(!client.HasProp(Prop_Send, "m_iKnifeChildOnly"), "parent has no child-only fields");

    for (int k; k < view_as<int>(F_Count); k++)
    {
        FieldKind kind = view_as<FieldKind>(k);
        for (int shape; shape < 2; shape++)
        {
            char name[64];
            Format(name, sizeof(name), "%s%s", g_Fields[k], shape ? "Array" : "");
            bool exists = client.HasProp(Prop_Send, name);
            Check(exists, "RecvProp %s exists", name);
            if (!exists) continue; // Log all missing properties instead of aborting the callback.
            PropFieldType fieldType;
            int bits, localOffset, arraySize;
            int sendOffset = FindSendPropInfo(slot == 1 ? CHILD_NET : KNIFE_NET, name, fieldType, bits, localOffset, arraySize);
            int dataOffset = FindDataMapInfo(ServerEntity(slot), name);
            Check(sendOffset >= 0 && sendOffset == dataOffset && arraySize == (shape ? ELEMENTS : 0),
                "%s server send/data=%d/%d type=%d bits=%d array=%d", name, sendOffset, dataOffset, fieldType, bits, arraySize);
            Check(client.GetRecvPropOffset(name) == -1 && client.GetRecvPropOffset(name, true) == -1,
                "%s has sidecar sentinel, not an object offset", name);
            if (shape) Check(client.GetPropArraySize(Prop_Send, name) == ELEMENTS, "%s array size=%d", name, ELEMENTS);
            for (int e; e < (shape ? ELEMENTS : 1); e++)
            {
                int base = PatternBase(slot, revision, e);
                switch (kind)
                {
                    case F_Float, F_Time, F_Angle:
                    {
                        float actual = client.GetPropFloat(Prop_Send, name, e), expected = FloatValue(kind, base);
                        Check(FloatAbs(actual - expected) <= (kind == F_Angle ? 0.1 : 0.001),
                            "s%d r%d %s[%d] actual=%.6f expected=%.6f", slot, revision, name, e, actual, expected);
                    }
                    case F_Vector, F_VectorXY, F_QAngle:
                    {
                        float actual[3], expected[3];
                        client.GetPropVector(Prop_Send, name, actual, e);
                        VectorValue(kind, base, expected, true);
                        for (int axis; axis < 3; axis++)
                            Check(FloatAbs(actual[axis] - expected[axis]) <= (kind == F_QAngle ? 0.1 : 0.001),
                                "s%d r%d %s[%d].%d actual=%.6f expected=%.6f", slot, revision, name, e, axis, actual[axis], expected[axis]);
                    }
                    case F_String:
                    {
                        char actual[512], expected[64];
                        client.GetPropString(Prop_Send, name, actual, sizeof(actual), e);
                        StringValue(slot, revision, e, expected, sizeof(expected));
                        Check(StrEqual(actual, expected), "s%d r%d %s[%d] actual='%s' expected='%s'",
                            slot, revision, name, e, actual, expected);
                    }
                    case F_Handle:
                    {
                        int target = HandleTarget(slot, revision, e);
                        CClientEntity actual = CClientEntity(client.GetPropEntity(Prop_Send, name, e));
                        Check(target == -1 ? actual.GetRef() == -1 :
                            (actual.IsValid() && actual.GetHandleRef() == CClientEntityManager.FromEntIndex(target).GetHandleRef()),
                            "s%d r%d %s[%d] client-ref=%d expected-index=%d", slot, revision, name, e, actual.GetRef(), target);
                    }
                    default:
                    {
                        int actual = client.GetProp(Prop_Send, name, FieldSize(kind), e);
                        int expected = IntegerValue(kind, base);
                        Check(actual == expected, "s%d r%d %s[%d] actual=%d/0x%X expected=%d/0x%X",
                            slot, revision, name, e, actual, actual, expected, expected);
                    }
                }
            }
        }
    }
    int base = PatternBase(slot, revision, 0);
    Check(client.GetProp(Prop_Send, "m_iKnifeUnsigned") == (0xFEDCBA00 | base), "unsigned 32-bit high bit preserved");
    Check(client.GetProp(Prop_Send, "m_iKnifeVarInt") == 120000 + base, "unsigned VarInt decoded");
    Check(FloatAbs(client.GetPropFloat(Prop_Send, "m_flKnifeQuantized") - (-10.0 + float(base) * 0.3)) < 0.06,
        "12-bit bounded float quantization tolerance 0.06");
    Check(FloatAbs(client.GetPropFloat(Prop_Send, "m_flKnifeCoord") - (4096.25 + float(base))) < 0.032,
        "coordinate encoding tolerance 1/32");
    float normal[3];
    client.GetPropVector(Prop_Send, "m_vecKnifeNormal", normal);
    Check(FloatAbs(normal[0] - 0.6) < 0.001 && FloatAbs(normal[1] - 0.8) < 0.001 && FloatAbs(normal[2]) < 0.04,
        "normal encoding/reconstructed Z (%.5f, %.5f, %.5f)", normal[0], normal[1], normal[2]);
    char bounded[128];
    client.GetPropString(Prop_Send, "m_iszKnifeBounded", bounded, sizeof(bounded));
    Check(StrEqual(bounded, "0123456789ABCDE"), "16-byte client string buffer truncates+terminates: '%s'", bounded);
}

void VerifyStock()
{
    int entity = EntRefToEntIndex(g_StockRef);
    if (entity == -1) { Check(false, "stock control crowbar still exists"); return; }
    CClientEntity client = CClientEntityManager.FromEntIndex(entity);
    if (!client.IsValid()) { Check(false, "stock crowbar reached client (PVS)"); return; }
    char network[96];
    client.GetNetworkClass(network, sizeof(network));
    Check(StrEqual(network, CROWBAR_NET), "shared physical vtable leaves stock crowbar class=%s", network);
    Check(!client.HasProp(Prop_Send, "m_iKnifeInt"), "stock crowbar has no knife sidecar fields");
}

void VerifyLocalWrites(int slot)
{
    CClientEntity client = CClientEntity(g_Knives[slot].clientRef);
    int entity = ServerEntity(slot);
    // Local setters exercise every kind/array element and restore values.
    for (int k; k < view_as<int>(F_Count); k++)
    {
        char name[64]; Format(name, sizeof(name), "%sArray", g_Fields[k]);
        FieldKind kind = view_as<FieldKind>(k);
        switch (kind)
        {
            case F_Float, F_Time, F_Angle:
            {
                float old = client.GetPropFloat(Prop_Send, name, 1);
                client.SetPropFloat(Prop_Send, name, 42.5, 1);
                Check(client.GetPropFloat(Prop_Send, name, 1) == 42.5, "local float setter %s", name);
                client.SetPropFloat(Prop_Send, name, old, 1);
            }
            case F_Vector, F_VectorXY, F_QAngle:
            {
                float old[3], value[3] = {7.0, 8.0, 9.0}, actual[3];
                client.GetPropVector(Prop_Send, name, old, 1);
                client.SetPropVector(Prop_Send, name, value, 1);
                client.GetPropVector(Prop_Send, name, actual, 1);
                Check(actual[0] == 7.0 && actual[1] == 8.0 && actual[2] == (kind == F_VectorXY ? 0.0 : 9.0),
                    "local vector setter %s (XY must not write Z)", name);
                client.SetPropVector(Prop_Send, name, old, 1);
            }
            case F_String:
            {
                char old[512], actual[512];
                client.GetPropString(Prop_Send, name, old, sizeof(old), 1);
                client.SetPropString(Prop_Send, name, "client only", 1);
                client.GetPropString(Prop_Send, name, actual, sizeof(actual), 1);
                Check(StrEqual(actual, "client only"), "local string setter");
                char server[512]; GetEntPropString(entity, Prop_Data, name, server, sizeof(server), 1);
                Check(StrEqual(server, old), "client string write did not alter server string_t");
                client.SetPropString(Prop_Send, name, old, 1);
            }
            case F_Handle:
            {
                int old = client.GetPropEntity(Prop_Send, name, 1);
                client.SetPropEntity(Prop_Send, name, -1, 1);
                Check(client.GetPropEntity(Prop_Send, name, 1) == -1, "local EHandle clear");
                Check(GetEntPropEnt(entity, Prop_Data, name, 1) == EntRefToEntIndex(g_StockRef), "server handle unchanged");
                client.SetPropEntity(Prop_Send, name, old, 1);
            }
            default:
            {
                int old = client.GetProp(Prop_Send, name, FieldSize(kind), 1);
                int value = kind == F_Bool ? 1 - old : 17;
                client.SetProp(Prop_Send, name, value, FieldSize(kind), 1);
                Check(client.GetProp(Prop_Send, name, FieldSize(kind), 1) == value, "local integer setter %s", name);
                Check(GetEntProp(entity, Prop_Data, name, FieldSize(kind), 1) == old, "server field unchanged %s", name);
                client.SetProp(Prop_Send, name, old, FieldSize(kind), 1);
            }
        }
    }
}

public Action Command_Test(int caller, int args)
{
    if (g_Running) { ReplyToCommand(caller, "[KNIFE] Test already running."); return Plugin_Handled; }
    for (int i; i < KNIVES; i++)
        if (ServerEntity(i) != -1 || CClientEntity(g_Knives[i].clientRef).IsValid())
        { ReplyToCommand(caller, "[KNIFE] Run sm_knife_remove and wait for client deletion first."); return Plugin_Handled; }
    int player = caller;
    if (player == 0 || !IsClientInGame(player))
        for (int i = 1; i <= MaxClients; i++) if (IsClientInGame(i) && !IsFakeClient(i)) { player = i; break; }
    if (player < 1) { ReplyToCommand(caller, "[KNIFE] Join the game first (entities need a viewer/PVS)."); return Plugin_Handled; }

    if (!FileExists("scripts/gameplay/weapons/weapon_knife.dmx", true) ||
        !FileExists("scripts/gameplay/weapons/weapon_knife_child.dmx", true))
    {
        ReplyToCommand(caller, "[KNIFE] Missing knife/child DMX. Install tests/knife-game-fixture into bms on BOTH sides; restart.");
        return Plugin_Handled;
    }

    g_Passed = g_Failed = 0;
    CheckStaleRefs(0);
    char mode[16]; GetCmdArg(1, mode, sizeof(mode));
    g_Hold = StrEqual(mode, "hold");
    float origin[3], angles[3], direction[3], right[3];
    GetClientEyePosition(player, origin); GetClientEyeAngles(player, angles);
    GetAngleVectors(angles, direction, right, NULL_VECTOR);
    for (int axis; axis < 3; axis++) origin[axis] += direction[axis] * 96.0;
    int control = CreateEntityByName("weapon_crowbar");
    if (control == -1) { Check(false, "create stock control crowbar"); return Plugin_Handled; }
    g_StockRef = EntIndexToEntRef(control);
    if (!DispatchSpawn(control)) { RemoveEntity(control); g_StockRef = -1; Check(false, "spawn stock crowbar"); return Plugin_Handled; }
    TeleportEntity(control, origin, NULL_VECTOR, NULL_VECTOR);
    SetEntityMoveType(control, MOVETYPE_NONE);
    for (int slot; slot < KNIVES; slot++)
    {
        g_Knives[slot].serverRef = g_Knives[slot].clientRef = -1;
        g_Knives[slot].constructors = g_Knives[slot].created = 0;
        g_Knives[slot].removed = g_Knives[slot].destroyed = 0;
        g_Creating = slot;
        int entity = CreateEntityByName(slot == 1 ? KNIFE_CHILD : KNIFE);
        g_Creating = -1;
        Check(entity != -1, "create knife slot=%d", slot);
        if (entity == -1) { RemoveOwned(); return Plugin_Handled; }
        bool spawned = DispatchSpawn(entity);
        Check(spawned, "DispatchSpawn knife slot=%d", slot);
        if (!spawned) { RemoveOwned(); return Plugin_Handled; }
        for (int axis; axis < 3; axis++) origin[axis] += right[axis] * 24.0;
        TeleportEntity(entity, origin, NULL_VECTOR, NULL_VECTOR);
        SetEntityMoveType(entity, MOVETYPE_NONE);
        WritePattern(slot, 1); // Stock Spawn may touch its own inherited data.
        char network[96]; GetEntityNetClass(entity, network, sizeof(network));
        Check(StrEqual(network, slot == 1 ? CHILD_NET : KNIFE_NET), "server GetServerClass=%s", network);
    }
    ServerCommand("cbasenpc_dump_netclasses " ... KNIFE_NET);
    ServerCommand("cbasenpc_dump_clientclasses " ... KNIFE_NET);
    ServerCommand("cbasenpc_dump_netclasses " ... CHILD_NET);
    ServerCommand("cbasenpc_dump_clientclasses " ... CHILD_NET);
    if (!CClientEntityManager.IsAvailable())
    {
        LogMessage("[KNIFE] SKIP local client assertions (dedicated). Server entities remain for a matching remote client; no end-to-end PASS claimed.");
        return Plugin_Handled;
    }
    g_Running = true; g_Phase = 0; g_Deadline = GetEngineTime() + 20.0;
    g_Timer = CreateTimer(0.1, Timer_Test, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    ReplyToCommand(caller, "[KNIFE] Started. Keep the three weapons visible; sm_knife_dump for diagnostics.");
    return Plugin_Handled;
}

bool Ready(int slot)
{
    CClientEntity client = CClientEntity(g_Knives[slot].clientRef);
    return client.IsValid() && g_Knives[slot].created == 1 &&
        client.HasProp(Prop_Send, "m_iKnifeRevision") &&
        client.GetProp(Prop_Send, "m_iKnifeRevision") == g_Knives[slot].revision;
}
public Action Timer_Test(Handle timer)
{
    if (!g_Running) { g_Timer = null; return Plugin_Stop; }
    if (GetEngineTime() > g_Deadline)
    {
        Check(false, "timeout phase=%d: inspect logs, PVS, ClassID and decoder; this is NOT a passing test", g_Phase);
        Command_Dump(0, 0);
        g_Running = false; g_Timer = null;
        return Plugin_Stop;
    }
    if (g_Phase < 3)
    {
        if (!Ready(0) || !Ready(1)) return Plugin_Continue;
        CClientEntity control = CClientEntityManager.FromEntIndex(EntRefToEntIndex(g_StockRef));
        if (!control.IsValid()) return Plugin_Continue;
        for (int slot; slot < KNIVES; slot++) VerifyKnife(slot);
        VerifyStock();
        if (g_Hold && g_Phase == 0)
        {
            g_Running = false; g_Timer = null;
            LogMessage("[KNIFE] HOLD after initial decode: PASS=%d FAIL=%d. Manual/negative tests enabled; sm_knife_remove to clean up.", g_Passed, g_Failed);
            return Plugin_Stop;
        }
        if (g_Phase == 0)
        {
            for (int slot; slot < KNIVES; slot++) VerifyLocalWrites(slot);
            // Also detects writes past a VectorXY/string element into its neighbor.
            for (int slot; slot < KNIVES; slot++) VerifyKnife(slot);
            CBaseEntity(ServerEntity(0)).SetClassname("weapon_knife_renamed");
            for (int slot; slot < KNIVES; slot++) WritePattern(slot, 2);
        }
        else if (g_Phase == 1)
        {
            CBaseEntity(ServerEntity(0)).SetClassname(KNIFE);
            for (int slot; slot < KNIVES; slot++) WritePattern(slot, 3); // strings/handles become empty/invalid
        }
        else RemoveEntity(ServerEntity(0));
        g_Phase++;
        g_Deadline = GetEngineTime() + 20.0;
        return Plugin_Continue;
    }
    int deletedSlot = g_Phase == 3 ? 0 : 1;
    if (CClientEntity(g_Knives[deletedSlot].clientRef).IsValid()) return Plugin_Continue;
    Check(g_Knives[deletedSlot].removed == 1 && g_Knives[deletedSlot].destroyed == 1,
        "slot=%d release/list deletion are paired, exactly once", deletedSlot);
    CheckStaleRefs(0);
    VerifyStock();
    if (g_Phase == 3)
    {
        if (!Ready(1)) { Check(false, "deleting knife 0 must not detach knife 1"); }
        else VerifyKnife(1);
        RemoveEntity(ServerEntity(1)); g_Phase = 4; g_Deadline = GetEngineTime() + 20.0;
        return Plugin_Continue;
    }
    int control = EntRefToEntIndex(g_StockRef);
    if (control != -1) RemoveEntity(control);
    g_StockRef = -1;
    g_Running = false; g_Timer = null;
    LogMessage("[KNIFE] ===== %s: PASS=%d FAIL=%d; 3 network revisions, local writes, classname update, deletion =====",
        g_Failed == 0 ? "AUTOMATIC PHASES PASSED" : "TEST FAILED", g_Passed, g_Failed);
    LogMessage("[KNIFE] Run again for slot-reuse coverage; change map and rerun for schema/cache lifetime. See separate negative tests.");
    return Plugin_Stop;
}

void RemoveOwned()
{
    for (int slot; slot < KNIVES; slot++)
    {
        int entity = ServerEntity(slot);
        if (entity != -1) RemoveEntity(entity);
    }
    int control = EntRefToEntIndex(g_StockRef);
    if (control != -1) RemoveEntity(control);
    g_StockRef = -1;
}
public Action Command_Remove(int caller, int args)
{
    g_Running = false;
    if (g_Timer != null) { delete g_Timer; }
    RemoveOwned();
    ReplyToCommand(caller, "[KNIFE] Removed owned server entities; wait for client destruction before rerunning.");
    return Plugin_Handled;
}
public Action Command_Dump(int caller, int args)
{
    LogMessage("[KNIFE] phase=%d running=%d PASS=%d FAIL=%d tracked=%d", g_Phase, g_Running, g_Passed, g_Failed, CClientEntityManager.GetCount());
    for (int slot; slot < KNIVES; slot++)
    {
        CClientEntity client = CClientEntity(g_Knives[slot].clientRef);
        LogMessage("[KNIFE] slot=%d server=%d saved-client=0x%X valid=%d expected-revision=%d ctor/created/remove/destroy=%d/%d/%d/%d",
            slot, ServerEntity(slot), g_Knives[slot].clientRef, client.IsValid(), g_Knives[slot].revision,
            g_Knives[slot].constructors, g_Knives[slot].created, g_Knives[slot].removed, g_Knives[slot].destroyed);
        if (client.IsValid())
        {
            DumpIdentity(client);
            LogMessage("[KNIFE] slot=%d received seed=%d revision=%d int=%d", slot,
                client.GetProp(Prop_Send, "m_iKnifeSeed"), client.GetProp(Prop_Send, "m_iKnifeRevision"), client.GetProp(Prop_Send, "m_iKnifeInt"));
        }
    }
    return Plugin_Handled;
}
public Action Command_Classname(int caller, int args)
{
    int entity = ServerEntity(0);
    CClientEntity client = CClientEntity(g_Knives[0].clientRef);
    if (g_Running || entity == -1 || !client.IsValid())
    {
        ReplyToCommand(caller, "[KNIFE] Run sm_knife_test hold first and wait for HOLD.");
        return Plugin_Handled;
    }
    char name[128];
    if (args) GetCmdArg(1, name, sizeof(name));
    else strcopy(name, sizeof(name), "weapon_knife_renamed");
    CBaseEntity(entity).SetClassname(name); // No field writes or extra manual dirty.
    DataPack pack;
    CreateDataTimer(0.1, Timer_ClassnameOnly, pack, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
    pack.WriteCell(client.GetHandleRef());
    pack.WriteFloat(GetEngineTime() + 20.0);
    pack.WriteString(name);
    ReplyToCommand(caller, "[KNIFE] Waiting for classname-only replication: %s", name);
    return Plugin_Handled;
}
public Action Timer_ClassnameOnly(Handle timer, DataPack pack)
{
    pack.Reset();
    CClientEntity client = CClientEntity(pack.ReadCell());
    float deadline = pack.ReadFloat();
    char expected[128], actual[128];
    pack.ReadString(expected, sizeof(expected));
    if (!client.IsValid())
    {
        Check(false, "classname-only entity deleted before receiving %s", expected);
        return Plugin_Stop;
    }
    client.GetClassname(actual, sizeof(actual));
    if (StrEqual(actual, expected))
    {
        Check(true, "SetClassname alone replicated %s", expected);
        return Plugin_Stop;
    }
    if (GetEngineTime() < deadline) return Plugin_Continue;
    Check(false, "classname-only timeout: expected %s, got %s", expected, actual);
    return Plugin_Stop;
}
public Action Command_Negative(int caller, int args)
{
    char test[32]; GetCmdArg(1, test, sizeof(test));
    if (StrEqual(test, "late"))
    {
        LogMessage("[KNIFE] EXPECTED NATIVE ERROR: late schema registration must be rejected without a second rebuild.");
        CEntityFactoryClient late = new CEntityFactoryClient("weapon_knife_late");
        delete late;
        Check(false, "late client factory registration was incorrectly accepted");
        return Plugin_Handled;
    }
    CClientEntity client = CClientEntity(g_Knives[0].clientRef);
    if (!client.IsValid()) { ReplyToCommand(caller, "[KNIFE] Need a live knife. Run during the test or after a timeout."); return Plugin_Handled; }
    LogMessage("[KNIFE] EXPECTED NATIVE ERROR for '%s'; this callback should abort without memory changes.", test);
    if (StrEqual(test, "bounds")) client.GetProp(Prop_Send, "m_iKnifeIntArray", 4, ELEMENTS);
    else if (StrEqual(test, "type")) client.GetPropFloat(Prop_Send, "m_iKnifeInt");
    else if (StrEqual(test, "stockhandle_get")) client.GetPropEntity(Prop_Send, "m_iClip1");
    else if (StrEqual(test, "stockhandle_set")) client.SetPropEntity(Prop_Send, "m_iClip1", client.GetHandleRef());
    else if (StrEqual(test, "remove")) client.Remove();
    else { ReplyToCommand(caller, "Usage: sm_knife_negative late|bounds|type|stockhandle_get|stockhandle_set|remove"); return Plugin_Handled; }
    Check(false, "negative '%s' unexpectedly returned", test);
    return Plugin_Handled;
}
