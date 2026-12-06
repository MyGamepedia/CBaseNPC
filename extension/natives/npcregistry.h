#pragma once

#include "npc_tools_internal.h"
#include "shared/cbasenpc.h"

namespace natives::cbasenpc {

inline CExtNPC* GetExtNPC(IPluginContext* context, cell_t param) {
	if (param == INVALID_NPC_ID) {
		context->ThrowNativeError("Native called with INVALID_NPC index !");
		return nullptr;
	}

	if (!IsValidNPCID(param)) {
		context->ThrowNativeError("Npc index (%d) is out of bounds !", param);
		return nullptr;
	}

	CExtNPC* npc = GetRegisteredNPC(param);
	if (!npc) {
		context->ThrowNativeError("Invalid NPC (%d) !", param);
		return nullptr;
	}
	return npc;
}

}
