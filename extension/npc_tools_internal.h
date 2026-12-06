#ifndef NPC_TOOLS_INTERNAL_H
#define NPC_TOOLS_INTERNAL_H

#include "shared/ICBaseNPCTools.h"
#include <const.h>

inline bool IsValidNPCID(int id) { return id >= 0 && id < MAX_NPCS; }
inline bool IsValidNPCEntityIndex(int index) { return index > 0 && index < NUM_ENT_ENTRIES; }

int GetNPCEntityIndex(CBaseEntity* entity);
CExtNPC* GetRegisteredNPC(int id);
CExtNPC* FindRegisteredNPC(CBaseEntity* entity);

class BaseNPC_Tools_API : public ICBaseNPCTools
{
public:
	virtual const char* GetInterfaceName() override final;
	virtual unsigned int GetInterfaceVersion() override final;
	virtual int GrantID(CBaseEntity* ent, CExtNPC* npc) override final;
	virtual CExtNPC* DeleteNPC(CExtNPC* npc) override final;
	virtual CExtNPC* DeleteNPCByEntIndex(int index) override final;
	virtual INextBot* GetNextBotOfEntity(CBaseEntity* pEntity) override final;
};

extern CExtNPC* g_objNPC[MAX_NPCS];
extern CExtNPC* g_objNPC2[NUM_ENT_ENTRIES];

#endif // NPC_TOOLS_INTERNAL_H
