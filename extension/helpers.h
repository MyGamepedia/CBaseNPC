#ifndef _HELPERS_H_INCLUDED_
	#define _HELPERS_H_INCLUDED_

#pragma once

#include "smsdk_ext.h"
#include <iserverunknown.h>
#include <iservernetworkable.h>
#include <server_class.h>
#include <exception>
#include <stdexcept>
#include <string>

Handle_t CBaseNPCTrackNativeHandle(IPluginContext* context, Handle_t handle, IdentityToken_t* owner = nullptr);
IPlugin* CBaseNPCGetOwningPlugin(IPluginContext* context);
void CBaseNPCCheckNativeHandleAccess(IPluginContext* context, void* object, bool mutating);
void CBaseNPCForgetNativeHandleObject(void* object);
void CBaseNPCRevokeNativeHandleIdentity(IdentityToken_t* identity);
	
#define GETGAMEDATAOFFSET(name, var) \
	if(!g_pGameConf->GetOffset(name, &var) || var == -1) { snprintf(error, maxlength, "FAILED TO GET GAMEDATA OFFSET FOR %s", name); return false; } \
	else { smutils->LogMessage(myself, "FOUND GAMEDATA OFFSET FOR %s SUCCESSFULLY =| %i", name, var); } \

#define DEFINEHANDLE(name) \
	class C##name##Handler: public IHandleTypeDispatch \
	{ \
		public: \
			void OnHandleDestroy(HandleType_t type, void *object) \
			{ \
				name *p##name = (name *)object; \
				CBaseNPCForgetNativeHandleObject(object); \
				delete p##name; \
			} \
	}; \
	C##name##Handler g_##name##Handler; \
	HandleType_t g_##name##Handle; \

#define DEFINEHANDLEOBJ(name, obj) \
	class C##name##Handler: public IHandleTypeDispatch \
	{ \
		public: \
			void OnHandleDestroy(HandleType_t type, void *object) \
			{ \
				obj *p##name = (obj *)object; \
				CBaseNPCForgetNativeHandleObject(object); \
				delete p##name; \
			} \
	}; \
	C##name##Handler g_##name##Handler; \
	HandleType_t g_##name##Handle; \

#define DEFINEHANDLE2(name, objtype) \
	class C##name##Handler: public IHandleTypeDispatch \
	{ \
		public: \
			void OnHandleDestroy(HandleType_t type, void *object) \
			{ \
				objtype *p##name = (objtype *)object; \
				CBaseNPCForgetNativeHandleObject(object); \
				delete p##name; \
			} \
	}; \
	C##name##Handler g_##name##Handler; \
	HandleType_t g_##name##Handle; \

#define CREATEHANDLETYPE(name) \
	g_##name##Handle = handlesys->CreateType(#name, &g_##name##Handler, 0, nullptr, nullptr, myself->GetIdentity(), nullptr); \

#define CREATEHANDLE(name, obj) \
	CBaseNPCTrackNativeHandle(context, handlesys->CreateHandle(g_##name##Handle, obj, context->GetIdentity(), myself->GetIdentity(), nullptr)) \

#define REMOVEHANDLETYPE(name) \
	handlesys->RemoveType(g_##name##Handle, myself->GetIdentity()); \

#define REMOVEHANDLE(hnd) \
	HandleError dhnderr = handlesys->FreeHandle(hnd, &security); \
	if(dhnderr != HandleError_None) \
	{ \
		return pContext->ThrowNativeError("Invalid Handle %x (error %i: %s)", hnd, dhnderr, HandleErrorToString(dhnderr)); \
	} \

#define HANDLENAME(name) \
	g_##name##Handle \

#define READHANDLE(hnd, name, obj) \
	HandleError chnderr = handlesys->ReadHandle(hnd, g_##name##Handle, &security, (void **)&obj); \
	if (chnderr != HandleError_None) \
	{ \
		context->ThrowNativeError("Invalid Handle %x (error %i: %s)", hnd, chnderr, HandleErrorToString(chnderr)); \
		return nullptr; \
	} \

#define SH_MANUALHOOK_RECONFIGURE_CONFIG(name, sh) \
	if (config->GetOffset(name, &offset)) \
	{ \
		SH_MANUALHOOK_RECONFIGURE(sh, offset, 0, 0); \
	} \
	else \
	{ \
		snprintf(error, maxlength, "Couldn't find " name " offset!"); \
		return false; \
	}

inline void PawnVectorToVector(cell_t* vecAddr, Vector& vector)
{
	vector.x = sp_ctof(vecAddr[0]);
	vector.y = sp_ctof(vecAddr[1]);
	vector.z = sp_ctof(vecAddr[2]);
}

inline void PawnVectorToVector(cell_t* angAddr, QAngle& angle)
{
	angle.x = sp_ctof(angAddr[0]);
	angle.y = sp_ctof(angAddr[1]);
	angle.z = sp_ctof(angAddr[2]);
}

inline void PawnVectorToVector(cell_t* vecAddr, Vector* vector)
{
	vector->x = sp_ctof(vecAddr[0]);
	vector->y = sp_ctof(vecAddr[1]);
	vector->z = sp_ctof(vecAddr[2]);
}

inline void PawnVectorToVector(cell_t* angAddr, QAngle* angle)
{
	angle->x = sp_ctof(angAddr[0]);
	angle->y = sp_ctof(angAddr[1]);
	angle->z = sp_ctof(angAddr[2]);
}

inline void VectorToPawnVector(cell_t* vecAddr, const Vector vector)
{
	vecAddr[0] = sp_ftoc(vector.x);
	vecAddr[1] = sp_ftoc(vector.y);
	vecAddr[2] = sp_ftoc(vector.z);
}

inline void VectorToPawnVector(cell_t* angAddr, const QAngle angle)
{
	angAddr[0] = sp_ftoc(angle.x);
	angAddr[1] = sp_ftoc(angle.y);
	angAddr[2] = sp_ftoc(angle.z);
}

inline void VectorToPawnVector(cell_t* vecAddr, const Vector* vector)
{
	vecAddr[0] = sp_ftoc(vector->x);
	vecAddr[1] = sp_ftoc(vector->y);
	vecAddr[2] = sp_ftoc(vector->z);
}

inline void VectorToPawnVector(cell_t* angAddr, const QAngle* angle)
{
	angAddr[0] = sp_ftoc(angle->x);
	angAddr[1] = sp_ftoc(angle->y);
	angAddr[2] = sp_ftoc(angle->z);
}

inline cell_t PtrToPawnAddress(const void* ptr) {
#ifdef KE_ARCH_X64
	return g_pSM->ToPseudoAddress(ptr);
#else
	return (cell_t)ptr;
#endif
}

inline void* PawnAddressToPtr(cell_t addr) {
#ifdef KE_ARCH_X64
	return (void*)g_pSM->FromPseudoAddress(param);
#else
	return (void*)addr;
#endif
}

//-----------------------------------------------------------------------------
// Purpose: Only natives declared as Address use SourcePawn's hidden int64 buffer.
//          Methodmap handles and the C++ adapter still use individual cells.
//-----------------------------------------------------------------------------
inline bool UsesWidePawnAddress( IPluginContext *pContext )
{
#if SOURCE_ENGINE == SE_BMS && defined(__linux__) && defined(__i386__)
	return pContext->GetRuntime()->FindPubvarByName( "__Int64_Address__", nullptr ) == SP_ERROR_NONE;
#else
	return false;
#endif
}

//-----------------------------------------------------------------------------
// Purpose: Zero-extend native i386 pointers when returning a SourcePawn Address.
//-----------------------------------------------------------------------------
inline cell_t ReturnPawnAddress( IPluginContext *pContext, const cell_t *pParams, const void *pAddress )
{
	if ( UsesWidePawnAddress( pContext ) )
	{
		cell_t *pOutput = nullptr;
		const int error = pContext->LocalToPhysAddr( pParams[1], &pOutput );
		if ( error != SP_ERROR_NONE )
			return pContext->ThrowNativeErrorEx( error, "Could not write Address return value" );

		const int64_t value = reinterpret_cast<uintptr_t>( pAddress );
		memcpy( pOutput, &value, sizeof( value ) );
	}
	return PtrToPawnAddress( pAddress );
}

//-----------------------------------------------------------------------------
// Purpose: Decode an Address argument without treating a Pawn local as a pointer.
//-----------------------------------------------------------------------------
inline void *ReadPawnAddress( IPluginContext *pContext, cell_t argument )
{
	if ( !UsesWidePawnAddress( pContext ) )
		return PawnAddressToPtr( argument );

	cell_t *pInput = nullptr;
	const int error = pContext->LocalToPhysAddr( argument, &pInput );
	if ( error != SP_ERROR_NONE )
	{
		pContext->ThrowNativeErrorEx( error, "Could not read Address argument" );
		return nullptr;
	}

	return PawnAddressToPtr( pInput[0] );
}

//-----------------------------------------------------------------------------
// Purpose: Match the receiving plugin's Address format for callback arguments.
//-----------------------------------------------------------------------------
inline void PushPawnAddress( IPluginFunction *pCallback, const void *pAddress )
{
	if ( UsesWidePawnAddress( pCallback->GetParentContext() ) )
		pCallback->PushInt64( reinterpret_cast<uintptr_t>( pAddress ) );
	else
		pCallback->PushCell( PtrToPawnAddress( pAddress ) );
}

#if SOURCEPAWN_API_VERSION >= 0x0211
void MatrixToPawnMatrix(IPluginContext* context, cell_t* matAddr, const matrix3x4_t& mat);
void PawnMatrixToMatrix(IPluginContext* context, cell_t* matAddr, matrix3x4_t& mat);
#else
void MatrixToPawnMatrix(IPluginContext* context, cell_t* matAddr, const matrix3x4_t& mat);
void PawnMatrixToMatrix(IPluginContext* context, cell_t* matAddr, matrix3x4_t& mat);
#endif

const char *HandleErrorToString(HandleError err);

string_t AllocPooledString(const char *pszValue);


template<typename ReturnType, typename... Args>
class FCall
{
public:
	FCall() : func(nullptr) {};

	void Init(SourceMod::IGameConfig* config, const char* name)
	{
		if (!config->GetMemSig(name, reinterpret_cast<void**>(&func)) || !((void*)func))
		{
			std::string error("Failed to find signature: ");
			throw std::runtime_error(error + name);
		}
#ifdef DEBUG
		g_pSM->LogMessage(myself, "FCall<%s> Got addr 0x%08X!", name, (void*)func);
#endif
	}

	ReturnType operator()(Args... args)
	{
		return (*func)(args...);
	}

private:
	ReturnType (*func)(Args...);
};

template<typename ReturnType, typename... Args>
class CCall
{
protected:
	CCall() {};
	class funcEmptyClass {};

	// https://wiki.alliedmods.net/Virtual_Offsets_(Source_Mods)
	ReturnType Call(void* thisPtr, void* func, Args... args)
	{
		void **this_ptr = *(void ***)&thisPtr;
		union
		{
			ReturnType (funcEmptyClass::*mfpnew)(Args...);
#ifndef __linux__
			void *addr;
		} u;
		u.addr = func;
#else /* GCC's member function pointers all contain a this pointer adjustor. You'd probably set it to 0 */
			struct
			{
				void *addr;
				intptr_t adjustor;
			} s;
		} u;
		u.s.addr = func;
		u.s.adjustor = 0;
#endif
		return (ReturnType)(reinterpret_cast<funcEmptyClass*>(this_ptr)->*u.mfpnew)(args...);
	}
};

template<typename ReturnType, typename... Args>
class MCall;

template<typename ReturnType, typename... Args>
class VCall : public CCall<ReturnType, Args...>
{
public:
	VCall() : offset(0) {};

	void Init(SourceMod::IGameConfig* config, const char* name)
	{
		if (!config->GetOffset(name, &offset))
		{
			std::string error("Failed to find offset: ");
			throw std::runtime_error(error + name);
		}
#ifdef DEBUG
		g_pSM->LogMessage(myself, "VCall<%s> Got offset %d", name, offset);
#endif
	}

	template<typename Function>
	void Init(Function f)
	{
		SourceHook::MemFuncInfo mfi = {true, -1, 0, 0};
		SourceHook::GetFuncInfo(f, mfi);
		if (mfi.thisptroffs < 0 || !mfi.isVirtual)
		{
			throw new std::runtime_error("Given function instance is not virtual!");
		}
		offset = mfi.vtblindex;
	}

	template<typename hackClass>
	void* Replace(void** vtable, ReturnType (hackClass::*infecfunc)(Args...))
	{
		void* func = nullptr;
		union
		{
			ReturnType (hackClass::*mfpnew)(Args...);
#ifndef __linux__
			void *addr;
		} u;
		u.mfpnew = infecfunc;
		func = u.addr;
#else
			struct
			{
				void *addr;
				intptr_t adjustor;
			} s;
		} u;
		u.mfpnew = infecfunc;
		func = u.s.addr;
#endif
		void* oldFunc = vtable[offset];
		vtable[offset] = func;
		return oldFunc;
	}

	template<typename hackClass>
	void* Replace(void** vtable, ReturnType (hackClass::*infecfunc)(Args...), MCall<ReturnType, Args...>& pOriginalCall)
	{
		void* pOldFunc = Replace(vtable, infecfunc);
		pOriginalCall.Init(pOldFunc);
		return pOldFunc;
	}

	ReturnType operator()(void* thisPtr, Args... args)
	{
		void **vtable = *(void ***)thisPtr;
		void *func = vtable[offset];

		return this->Call(thisPtr, func, args...);
	}

private:
	int offset;
};

template<typename ReturnType, typename... Args>
class MCall : public CCall<ReturnType, Args...>
{
public:
	MCall() : func(nullptr) {};

	void Init(SourceMod::IGameConfig* config, const char* name)
	{
		if (!config->GetMemSig(name, &func) || !func)
		{
			std::string error("Failed to find signature: ");
			throw std::runtime_error(error + name);
		}
#ifdef DEBUG
		g_pSM->LogMessage(myself, "MCall<%s> Got addr 0x%08X!", name, func);
#endif
	}

	void Init(void* addr)
	{
		func = addr;
	}

	ReturnType operator()(void* thisPtr, Args... args)
	{
		return this->Call(thisPtr, func, args...);
	}

private:
	void* func;
};

void** vtable_dup(void* thisPtr, size_t numFuncs);
void vtable_replace(void* thisPtr, void** newVtable);

/*template<typename ReturnType, typename... Args>
class vtableChange
{
	template<typename X>
	vtableChange(void* thisPtr, void* detour, X instance)
	{
		SourceHook::MemFuncInfo mfi = {true, -1, 0, 0};
		SourceHook::GetFuncInfo(instance, mfi);
		if (mfi.thisptroffs < 0 || !mfi.isVirtual)
		{
			throw new std::invalid_argument("Given function instance is not virtual!");
		}

		void **vtable = *(void ***)thisPtr;
		void *func = vtable[mfi.vtblindex];
		this->mOriginal.Init(func);
		this->mDetour.Init(detour);
		this->realThis = thisPtr;
	}
private:
	void* newThis;
	void* realThis;
	MCall<ReturnType, Args...> mDetour;
	MCall<ReturnType, Args...> mOriginal;
};*/

#endif
