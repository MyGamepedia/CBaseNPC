#include "extension.h"
#include "npc_tools_internal.h"
#include "shared/cbasenpc.h"
#include "ehandle.h"
#include "sourcesdk/baseentity.h"

EHANDLE g_registeredNPCS[MAX_NPCS];
CExtNPC* g_objNPC[MAX_NPCS];
// Includes both edict-backed and server-only entries, using the selected SDK.
CExtNPC* g_objNPC2[NUM_ENT_ENTRIES];

namespace {
void ClearNPCRegistration(int id) {
	CExtNPC* npc = g_objNPC[id];
	const EHANDLE& handle = g_registeredNPCS[id];
	if (handle.IsValid()) {
		int index = handle.GetEntryIndex();
		if (IsValidNPCEntityIndex(index) && g_objNPC2[index] == npc) {
			g_objNPC2[index] = nullptr;
		}
	}
	g_objNPC[id] = nullptr;
	g_registeredNPCS[id] = nullptr;
}
}

int GetNPCEntityIndex(CBaseEntity* entity) {
	if (!entity || !entity->GetRefEHandle().IsValid()) {
		return -1;
	}
	return entity->GetRefEHandle().GetEntryIndex();
}

CExtNPC* GetRegisteredNPC(int id) {
	if (!IsValidNPCID(id)) {
		return nullptr;
	}
	CExtNPC* npc = g_objNPC[id];
	CBaseEntity* entity = g_registeredNPCS[id].Get();
	if (!npc || !entity || npc->GetID() != id || npc->GetEntity() != entity) {
		return nullptr;
	}
	int index = GetNPCEntityIndex(entity);
	return IsValidNPCEntityIndex(index) && g_objNPC2[index] == npc ? npc : nullptr;
}

CExtNPC* FindRegisteredNPC(CBaseEntity* entity) {
	int index = GetNPCEntityIndex(entity);
	if (!IsValidNPCEntityIndex(index)) {
		return nullptr;
	}
	CExtNPC* npc = g_objNPC2[index];
	return npc && GetRegisteredNPC(npc->GetID()) == npc && npc->GetEntity() == entity
		? npc : nullptr;
}

const char* BaseNPC_Tools_API::GetInterfaceName() {
	return SMINTERFACE_CBASENPC_TOOLS_NAME;
}

unsigned int BaseNPC_Tools_API::GetInterfaceVersion() {
	return SMINTERFACE_CBASENPC_TOOLS_VERSION;
}

int BaseNPC_Tools_API::GrantID(CBaseEntity* ent, CExtNPC* npc) {
	if (!npc) {
		return INVALID_NPC_ID;
	}

	// BCompat refs for server-only entities contain serial bits; they are not
	// array indices. The handle entry covers the full entity list on each game.
	int searchIndex = GetNPCEntityIndex(ent);
	if (!IsValidNPCEntityIndex(searchIndex))
	{
		DeleteNPC(npc);
		return INVALID_NPC_ID;
	}

	int freeID = INVALID_NPC_ID;
	int existingID = INVALID_NPC_ID;
	for (int ID = 0; ID < MAX_NPCS; ID++)
	{
		CBaseEntity* registered = g_registeredNPCS[ID].Get();
		if (registered == ent && g_objNPC[ID])
		{
			existingID = ID;
		}
		else if (!registered || !g_objNPC[ID] || g_objNPC[ID] == npc) {
			ClearNPCRegistration(ID);
			if (freeID == INVALID_NPC_ID) {
				freeID = ID;
			}
		}
	}

	if (existingID != INVALID_NPC_ID) {
		freeID = existingID;
	}
	if (freeID != INVALID_NPC_ID) {
		g_registeredNPCS[freeID] = ent;
		g_objNPC[freeID] = npc;
		g_objNPC2[searchIndex] = npc;
		return freeID;
	}
	return INVALID_NPC_ID;
}

CExtNPC* BaseNPC_Tools_API::DeleteNPC(CExtNPC* npc) {
	if (!npc || !IsValidNPCID(npc->GetID())) {
		return nullptr;
	}
	
	if (g_objNPC[npc->GetID()] != npc) {
		return nullptr;
	}

	// Use the stored handle's entry even if the entity has already gone away.
	ClearNPCRegistration(npc->GetID());
	return npc;
}

CExtNPC* BaseNPC_Tools_API::DeleteNPCByEntIndex(int index) {
	if (!IsValidNPCEntityIndex(index)) {
		return nullptr;
	}

	CExtNPC* npc = g_objNPC2[index];
	if (!npc || !IsValidNPCID(npc->GetID()) || g_objNPC[npc->GetID()] != npc ||
		!g_registeredNPCS[npc->GetID()].IsValid() ||
		g_registeredNPCS[npc->GetID()].GetEntryIndex() != index) {
		g_objNPC2[index] = nullptr;
		return nullptr;
	}
	ClearNPCRegistration(npc->GetID());
	return npc;
}

INextBot* BaseNPC_Tools_API::GetNextBotOfEntity(CBaseEntity* pEntity) {
	return pEntity->MyNextBotPointer();
}
