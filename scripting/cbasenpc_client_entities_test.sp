#include <sourcemod>
#define CBASENPC_BLACKMESA
#include <cbasenpc>

ArrayList g_DestroyedRefs;

public Plugin myinfo =
{
  name = "CBaseNPC client entity test",
  author = "danii / OpenAI",
  description = "Tests CBaseNPC client identities, references and lifecycle",
  version = "0.2.0",
  url = ""
};

public void OnPluginStart()
{
  g_DestroyedRefs = new ArrayList();
  RegAdminCmd("sm_cbasenpc_client_verify", Command_Verify, ADMFLAG_ROOT,
              "Validate all live proper refs and refs retained from deletion callbacks");
  PrintToServer("[CBASENPC client] available=%d tracked=%d", CClientEntityManager.IsAvailable(), CClientEntityManager.GetCount());
  RegAdminCmd("sm_cbasenpc_client_dump", Command_DumpClientEntities, ADMFLAG_ROOT,
                "sm_cbasenpc_client_dump [limit] - dump tracked client entities");
  RegAdminCmd("sm_cbasenpc_client_find", Command_FindClientEntities, ADMFLAG_ROOT,
                "sm_cbasenpc_client_find <classname>");
  RegAdminCmd("sm_cbasenpc_client_indextoref", Command_IndexToRef, ADMFLAG_ROOT,
                "sm_cbasenpc_client_indextoref <networked index>");
  RegAdminCmd("sm_cbasenpc_client_reftoindex", Command_RefToIndex, ADMFLAG_ROOT,
                "sm_cbasenpc_client_reftoindex <client entref>");
  RegAdminCmd("sm_cbasenpc_client_entfromhandleaddress", Command_EntityFromHandleAddress, ADMFLAG_ROOT,
                "sm_cbasenpc_client_entfromhandleaddress <handle address> OR <holder ref> <handle offset>");
  PrintToServer("[CBASENPC client test] loaded; %d client entities are already tracked",
                CClientEntityManager.GetCount());
}

bool ParseAddress(const char[] text, Address &address)
{
  int parts[2];
  if (StringToInt64(text, parts, 0) != strlen(text))
    return false;

  int64 low = parts[0];
  if (low < 0)
    low += 4294967296;

  int64 value = view_as<int64>(parts[1]) * 4294967296 + low;
  if (value <= 0)
    return false;

  address = value;
  return true;
}

public Action Command_EntityFromHandleAddress(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  Address handleAddress;

  if (args == 1)
  {
    char argument[32];
    GetCmdArg(1, argument, sizeof(argument));
    if (!ParseAddress(argument, handleAddress))
    {
      ReplyToCommand(client, "[CBASENPC client] Invalid decimal or hexadecimal handle address");
      return Plugin_Handled;
    }
  }
  else if (args == 2)
  {
    int holderRef;
    int handleOffset;
    if (!GetCmdArgIntEx(1, holderRef) || !GetCmdArgIntEx(2, handleOffset) ||
        handleOffset < 0)
    {
      ReplyToCommand(client,
        "[CBASENPC client] Usage: sm_cbasenpc_client_entfromhandleaddress <holder clientEntRef> <handle offset>");
      return Plugin_Handled;
    }

    if (!CClientEntity(holderRef).IsValid())
    {
      ReplyToCommand(client, "[CBASENPC client] Holder ref %d is invalid", holderRef);
      return Plugin_Handled;
    }

    handleAddress = CClientEntity(holderRef).GetAddress() + view_as<Address>(handleOffset);
  }
  else
  {
    ReplyToCommand(client,
      "[CBASENPC client] Usage: sm_cbasenpc_client_entfromhandleaddress <handle address>");
    ReplyToCommand(client,
      "[CBASENPC client]    or: sm_cbasenpc_client_entfromhandleaddress <holder clientEntRef> <handle offset>");
    return Plugin_Handled;
  }

  int targetRef = view_as<int>(CClientEntityManager.FromHandleAddress(handleAddress));

  char handleAddressText[32];
  Int64ToStringEx(handleAddress, handleAddressText, sizeof(handleAddressText));
  if (targetRef == -1)
  {
    ReplyToCommand(client,
      "[CBASENPC client] handle_address=%s does not contain a valid tracked client entity handle",
      handleAddressText);
    return Plugin_Handled;
  }

  char classname[128];
  if (!CClientEntity(targetRef).GetClassname(classname, sizeof(classname)))
    strcopy(classname, sizeof(classname), "<unknown>");

  Address targetAddress = CClientEntity(targetRef).GetAddress();
  char targetAddressText[32];
  Int64ToStringEx(targetAddress, targetAddressText, sizeof(targetAddressText));

  ReplyToCommand(client,
    "[CBASENPC client] handle_address=%s -> ref=%d (0x%08X) entindex=%d address=%s classname=%s",
    handleAddressText, targetRef, targetRef,
    CClientEntity(targetRef).GetEntIndex(false), targetAddressText, classname);
  return Plugin_Handled;
}

public Action Command_IndexToRef(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int entityIndex;
  if (args < 1 || !GetCmdArgIntEx(1, entityIndex))
  {
    ReplyToCommand(client, "[CBASENPC client] Usage: sm_cbasenpc_client_indextoref <networked index>");
    return Plugin_Handled;
  }

  ReplyToCommand(client, "[CBASENPC client] index=%d ref=%d",
                 entityIndex, view_as<int>(CClientEntityManager.FromEntIndex(entityIndex)));
  return Plugin_Handled;
}

public Action Command_RefToIndex(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int clientRef;
  if (args < 1 || !GetCmdArgIntEx(1, clientRef))
  {
    ReplyToCommand(client, "[CBASENPC client] Invalid 32-bit integer client entref");
    return Plugin_Handled;
  }

  ReplyToCommand(client, "[CBASENPC client] ref=%d index=%d",
                 clientRef, CClientEntity(clientRef).GetEntIndex(false));
  return Plugin_Handled;
}

public Action Command_DumpClientEntities(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  int count = CClientEntityManager.GetCount();
  int limit = count;

  if (args >= 1)
  {
    char argument[16];
    GetCmdArg(1, argument, sizeof(argument));
    limit = StringToInt(argument);
    if (limit < 0)
      limit = 0;
    if (limit > count)
      limit = count;
  }

  ReplyToCommand(client, "[CBASENPC client] tracked=%d, dumping=%d", count, limit);

  for (int ordinal = 0; ordinal < limit; ordinal++)
  {
    int clientRef = view_as<int>(CClientEntityManager.GetByOrdinal(ordinal));
    int entIndex;
    char networkName[128];
    char mapClassname[128];
    char clientClassname[128];
    char replicatedClassname[512];
    char classname[128];
    CClientEntity(clientRef).GetClassnameDiagnostics(entIndex, networkName, sizeof(networkName), mapClassname, sizeof(mapClassname), clientClassname, sizeof(clientClassname), replicatedClassname, sizeof(replicatedClassname), classname, sizeof(classname));

    int properRef = CClientEntity(clientRef).GetHandleRef();
    Address address = CClientEntity(clientRef).GetAddress();
    int addressRef = view_as<int>(CClientEntityManager.FromAddress(address));

    char addressText[32];
    Int64ToStringEx(address, addressText, sizeof(addressText));

    ReplyToCommand(client,
      "[CBASENPC client] #%d ref=%d proper_ref=%d address_ref=%d entindex=%d address=%s network=%s map=%s client=%s replicated=%s effective=%s",
      ordinal, clientRef, properRef, addressRef, entIndex, addressText,
      networkName,
      mapClassname[0] ? mapClassname : "<null>",
      clientClassname[0] ? clientClassname : "<none>",
      replicatedClassname[0] ? replicatedClassname : "<none>",
      classname);
  }

  return Plugin_Handled;
}

public Action Command_FindClientEntities(int client, int args)
{
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] Client subsystem unavailable (expected on dedicated).");
    return Plugin_Handled;
  }
  if (args < 1)
  {
    ReplyToCommand(client,
      "[CBASENPC client] Usage: sm_cbasenpc_client_find <classname>");
    return Plugin_Handled;
  }

  char searchName[128];
  GetCmdArg(1, searchName, sizeof(searchName));

  int matches = 0;
  int clientRef = -1;
  while ((clientRef = view_as<int>(CClientEntityManager.FindByClassname(clientRef, searchName))) != -1)
  {
    char effectiveClassname[128];
    CClientEntity(clientRef).GetClassname(effectiveClassname, sizeof(effectiveClassname));
    ReplyToCommand(client,
      "[CBASENPC client] found ref=%d (0x%08X) effective_classname=%s",
      clientRef, clientRef, effectiveClassname);
    matches++;
  }

  ReplyToCommand(client,
    "[CBASENPC client] matches=%d pattern=%s", matches, searchName);
  return Plugin_Handled;
}

public void OnEntityCreatedClient(int clientEntRef,
                                  const char[] classname,
                                  Address clientAddress)
{
  int entIndex = CClientEntity(clientEntRef).GetEntIndex(false);
  int properRef = CClientEntity(clientEntRef).GetHandleRef();
  int addressRef = view_as<int>(CClientEntityManager.FromAddress(clientAddress));
  char addressText[32];
  Int64ToStringEx(clientAddress, addressText, sizeof(addressText));
  PrintToServer("[CBASENPC client created] ref=%d proper_ref=%d address_ref=%d entindex=%d address=%s classname=%s",
                clientEntRef, properRef, addressRef, entIndex, addressText, classname);
}

public void OnEntityDestroyedClient(int clientEntRef)
{
  int properRef = CClientEntity(clientEntRef).GetHandleRef();
  if (properRef != -1)
  {
    g_DestroyedRefs.Push(properRef);
    RequestFrame(CheckDestroyedRef, properRef);
  }
  bool valid = CClientEntity(clientEntRef).IsValid();
  Address address = CClientEntity(clientEntRef).GetAddress();
  int addressRef = view_as<int>(CClientEntityManager.FromAddress(address));
  char addressText[32];
  Int64ToStringEx(address, addressText, sizeof(addressText));

  PrintToServer("[CBASENPC client destroyed] ref=%d address_ref=%d valid=%d address=%s",
                clientEntRef, addressRef, valid, addressText);
}

public void CheckDestroyedRef(any properRef)
{
  if (CClientEntity(properRef).IsValid())
    LogError("[CBASENPC client] FAIL destroyed proper ref %d still resolves", properRef);
  else
    PrintToServer("[CBASENPC client] PASS destroyed proper ref %d is invalid", properRef);
}

public Action Command_Verify(int client, int args)
{
  int count = CClientEntityManager.GetCount();
  int failed, clientOnly;
  if (!CClientEntityManager.IsAvailable())
  {
    ReplyToCommand(client, "[CBASENPC client] unavailable; count=%d (dedicated expects 0)", count);
    return Plugin_Handled;
  }
  for (int ordinal = 0; ordinal < count; ordinal++)
  {
    CClientEntity entity = CClientEntityManager.GetByOrdinal(ordinal);
    if (!entity.IsValid())
    {
      failed++;
      continue;
    }
    CClientEntity stable = CClientEntity(entity.GetHandleRef());
    if (!stable.IsValid() || stable.GetAddress() != entity.GetAddress()
        || CClientEntityManager.FromAddress(entity.GetAddress()).GetRef() != entity.GetRef())
      failed++;
    if (entity.GetEntIndex(false) == -1)
      clientOnly++;
  }
  for (int i = 0; i < g_DestroyedRefs.Length; i++)
  {
    if (CClientEntity(g_DestroyedRefs.Get(i)).IsValid())
      failed++;
  }
  ReplyToCommand(client,
    "[CBASENPC client] %s live=%d client-only=%d destroyed-refs=%d failed=%d",
    failed == 0 ? "PASS" : "FAIL", count, clientOnly, g_DestroyedRefs.Length, failed);
  return Plugin_Handled;
}
