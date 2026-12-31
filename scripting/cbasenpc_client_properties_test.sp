#include <sourcemod>
#define CBASENPC_BLACKMESA
#include <cbasenpc>

public Plugin myinfo =
{
  name = "CBaseNPC client properties test",
  author = "danii / OpenAI",
  description = "Tests client datamap and RecvTable property natives",
  version = "0.1.0",
  url = ""
};

public void OnPluginStart()
{
  PrintToServer("[CBASENPC client] available=%d tracked=%d", CClientEntityManager.IsAvailable(), CClientEntityManager.GetCount());
  RegAdminCmd("sm_cbasenpc_client_props", Command_Properties, ADMFLAG_ROOT,
                "sm_cbasenpc_client_props <clientEntRef> - read common client fields");
  RegAdminCmd("sm_cbasenpc_client_props_roundtrip", Command_PropertiesRoundTrip, ADMFLAG_ROOT,
                "sm_cbasenpc_client_props_roundtrip <clientEntRef> - write the current values back");
  RegAdminCmd("sm_cbasenpc_client_removeclient", Command_RemoveClientEntity, ADMFLAG_ROOT,
                "sm_cbasenpc_client_removeclient <clientEntRef> - test CClientEntity.Remove");
}

bool ReadClientRefArgument(int client, int args, int &clientRef)
{
  if (args < 1 || !GetCmdArgIntEx(1, clientRef))
  {
    ReplyToCommand(client, "[CBASENPC client props] A signed 32-bit clientEntRef is required");
    return false;
  }

  if (!CClientEntity(clientRef).IsValid())
  {
    ReplyToCommand(client, "[CBASENPC client props] Invalid clientEntRef %d (0x%08X)",
                   clientRef, clientRef);
    return false;
  }
  return true;
}

public Action Command_Properties(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int clientRef;
  if (!ReadClientRefArgument(client, args, clientRef))
    return Plugin_Handled;

  char classname[128];
  char netclass[128];
  CClientEntity(clientRef).GetClassname(classname, sizeof(classname));
  bool hasNetclass = CClientEntity(clientRef).GetNetworkClass(netclass, sizeof(netclass));

  ReplyToCommand(client,
    "[CBASENPC client props] ref=%d classname=%s networkable=%d netclass=%s",
    clientRef, classname, CClientEntity(clientRef).IsNetworkable(),
    hasNetclass ? netclass : "<none>");

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_vecAbsOrigin"))
  {
    float origin[3];
    CClientEntity(clientRef).GetPropVector(Prop_Data, "m_vecAbsOrigin", origin);
    ReplyToCommand(client, "[CBASENPC client props] Data.m_vecAbsOrigin = %.3f %.3f %.3f",
                   origin[0], origin[1], origin[2]);
  }

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_fFlags"))
  {
    ReplyToCommand(client, "[CBASENPC client props] Data.m_fFlags = %d",
                   CClientEntity(clientRef).GetProp(Prop_Data, "m_fFlags"));
  }

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_ModelName"))
  {
    char modelName[PLATFORM_MAX_PATH];
    CClientEntity(clientRef).GetPropString(Prop_Data, "m_ModelName", modelName, sizeof(modelName));
    ReplyToCommand(client, "[CBASENPC client props] Data.m_ModelName = %s", modelName);
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_vecOrigin"))
  {
    float networkOrigin[3];
    CClientEntity(clientRef).GetPropVector(Prop_Send, "m_vecOrigin", networkOrigin);
    ReplyToCommand(client, "[CBASENPC client props] Recv.m_vecOrigin = %.3f %.3f %.3f (offset %d)",
                   networkOrigin[0], networkOrigin[1], networkOrigin[2],
                   CClientEntity(clientRef).GetRecvPropOffset("m_vecOrigin", true));
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_nModelIndex"))
  {
    int offset = CClientEntity(clientRef).GetRecvPropOffset("m_nModelIndex", true);
    int namedValue = CClientEntity(clientRef).GetProp(Prop_Send, "m_nModelIndex");
    int rawValue = offset > 0 ? CClientEntity(clientRef).GetData(offset) : -1;
    ReplyToCommand(client,
      "[CBASENPC client props] Recv.m_nModelIndex = %d (offset %d, raw %d)",
      namedValue, offset, rawValue);
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_hOwnerEntity"))
  {
    ReplyToCommand(client, "[CBASENPC client props] Recv.m_hOwnerEntity = %d",
                   CClientEntity(clientRef).GetPropEntity(Prop_Send, "m_hOwnerEntity"));
  }

  return Plugin_Handled;
}

public Action Command_PropertiesRoundTrip(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int clientRef;
  if (!ReadClientRefArgument(client, args, clientRef))
    return Plugin_Handled;

  int checks, failed;

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_fFlags"))
  {
    int value = CClientEntity(clientRef).GetProp(Prop_Data, "m_fFlags");
    CClientEntity(clientRef).SetProp(Prop_Data, "m_fFlags", value);
    if (!(CClientEntity(clientRef).GetProp(Prop_Data, "m_fFlags") == value)) failed++;
    checks++;
  }

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_vecAbsOrigin"))
  {
    float value[3];
    CClientEntity(clientRef).GetPropVector(Prop_Data, "m_vecAbsOrigin", value);
    CClientEntity(clientRef).SetPropVector(Prop_Data, "m_vecAbsOrigin", value);
    float after[3];
    CClientEntity(clientRef).GetPropVector(Prop_Data, "m_vecAbsOrigin", after);
    for (int i = 0; i < 3; i++)
      if (after[i] != value[i]) failed++;
    checks++;
  }

  if (CClientEntity(clientRef).HasProp(Prop_Data, "m_ModelName"))
  {
    char value[PLATFORM_MAX_PATH];
    CClientEntity(clientRef).GetPropString(Prop_Data, "m_ModelName", value, sizeof(value));
    CClientEntity(clientRef).SetPropString(Prop_Data, "m_ModelName", value);
    char after[PLATFORM_MAX_PATH];
    CClientEntity(clientRef).GetPropString(Prop_Data, "m_ModelName", after, sizeof(after));
    if (!StrEqual(value, after)) failed++;
    checks++;
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_nModelIndex"))
  {
    int value = CClientEntity(clientRef).GetProp(Prop_Send, "m_nModelIndex");
    CClientEntity(clientRef).SetProp(Prop_Send, "m_nModelIndex", value);
    if (!(CClientEntity(clientRef).GetProp(Prop_Send, "m_nModelIndex") == value)) failed++;
    checks++;
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_vecOrigin"))
  {
    float value[3];
    CClientEntity(clientRef).GetPropVector(Prop_Send, "m_vecOrigin", value);
    CClientEntity(clientRef).SetPropVector(Prop_Send, "m_vecOrigin", value);
    float after[3];
    CClientEntity(clientRef).GetPropVector(Prop_Send, "m_vecOrigin", after);
    for (int i = 0; i < 3; i++)
      if (after[i] != value[i]) failed++;
    checks++;
  }

  if (CClientEntity(clientRef).HasProp(Prop_Send, "m_hOwnerEntity"))
  {
    int value = CClientEntity(clientRef).GetPropEntity(Prop_Send, "m_hOwnerEntity");
    CClientEntity(clientRef).SetPropEntity(Prop_Send, "m_hOwnerEntity", value);
    if (!(CClientEntity(clientRef).GetPropEntity(Prop_Send, "m_hOwnerEntity") == value)) failed++;

    int offset = CClientEntity(clientRef).GetRecvPropOffset("m_hOwnerEntity", true);
    if (offset > 0)
    {
      CClientEntity(value).StoreHandle(CClientEntity(clientRef).GetAddress() + view_as<Address>(offset));
    }
    checks++;
  }


  // Exercise named/raw floats and vector memory without changing values.
  CClientEntity entity = CClientEntity(clientRef);
  if (entity.HasProp(Prop_Send, "m_flSimulationTime"))
  {
    float before = entity.GetPropFloat(Prop_Send, "m_flSimulationTime");
    entity.SetPropFloat(Prop_Send, "m_flSimulationTime", before);
    if (entity.GetPropFloat(Prop_Send, "m_flSimulationTime") != before) failed++;
    int offset = entity.GetRecvPropOffset("m_flSimulationTime", true);
    if (offset > 0)
    {
      float raw = entity.GetDataFloat(offset);
      entity.SetDataFloat(offset, raw);
      if (entity.GetDataFloat(offset) != raw) failed++;
    }
    checks++;
  }
  int vectorOffset = entity.GetRecvPropOffset("m_vecOrigin", true);
  if (vectorOffset > 0)
  {
    float before[3], after[3];
    entity.GetDataVector(vectorOffset, before);
    entity.SetDataVector(vectorOffset, before);
    entity.GetDataVector(vectorOffset, after);
    for (int i = 0; i < 3; i++)
      if (before[i] != after[i]) failed++;
    // Three float bit patterns also exercise raw cell-array access safely.
    int bits[3], afterBits[3];
    entity.GetDataArray(vectorOffset, bits, 3);
    entity.SetDataArray(vectorOffset, bits, 3);
    entity.GetDataArray(vectorOffset, afterBits, 3);
    for (int i = 0; i < 3; i++)
      if (bits[i] != afterBits[i]) failed++;
    checks += 2;
  }
  int ownerOffset = entity.GetRecvPropOffset("m_hOwnerEntity", true);
  if (ownerOffset > 0)
  {
    int owner = entity.GetDataEntity(ownerOffset);
    entity.SetDataEntity(ownerOffset, owner);
    if (entity.GetDataEntity(ownerOffset) != owner) failed++;
    checks++;
  }
  if (entity.HasProp(Prop_Send, "m_hMyWeapons"))
  {
    int count = entity.GetPropArraySize(Prop_Send, "m_hMyWeapons");
    for (int i = 0; i < count; i++)
    {
      int value = entity.GetPropEntity(Prop_Send, "m_hMyWeapons", i);
      entity.SetPropEntity(Prop_Send, "m_hMyWeapons", value, i);
      if (entity.GetPropEntity(Prop_Send, "m_hMyWeapons", i) != value) failed++;
      checks++;
    }
  }

  ReplyToCommand(client,
    "[CBASENPC client props] %s: %d same-value checks for ref %d; failed=%d",
    failed == 0 ? "PASS" : "FAIL", checks, clientRef, failed);
  return Plugin_Handled;
}

public Action Command_RemoveClientEntity(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int clientRef;
  if (!ReadClientRefArgument(client, args, clientRef))
    return Plugin_Handled;

  ReplyToCommand(client,
    "[CBASENPC client props] Calling CClientEntity.Remove for ref %d (networkable=%d)",
    clientRef, CClientEntity(clientRef).IsNetworkable());
  CClientEntity(clientRef).Remove();
  return Plugin_Handled;
}
