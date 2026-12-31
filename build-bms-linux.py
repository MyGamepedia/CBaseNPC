"""Cross-build the native Black Mesa extension with the SourceMod Zig toolchain."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import zipfile

root = Path(__file__).resolve().parent
os.chdir(root)
parser = argparse.ArgumentParser()
parser.add_argument('--zig', type=Path, default=root.parents[1]/'mmlauncher/build/zig15/ziglang/zig.exe')
args = parser.parse_args()
work = Path('build/linux')
work.mkdir(parents=True, exist_ok=True)
os.environ['ZIG_GLOBAL_CACHE_DIR'] = str((work/'cache').resolve())
sm = '../sourcemod'
sdk = '../hl2sdk-bms'
mm = '../metamod-source'
manifests = [json.loads(p.read_text()) for p in Path(sm, 'hl2sdk-manifests/manifests').glob('*.json')]
bms = next(m for m in manifests if m['name'] == 'bms')
target = '-target x86-linux-gnu.2.15 -O2 -fPIC -fvisibility=hidden -DNDEBUG -D_FILE_OFFSET_BITS=64 -fno-strict-aliasing'.split()
flags = '''-std=gnu++17 -shared -s -fvisibility-inlines-hidden -fno-threadsafe-statics
-fno-delete-null-pointer-checks -Wno-c++11-narrowing -Wno-date-time -Wno-inconsistent-missing-override
-Wno-expansion-to-defined -Wno-deprecated-declarations -Wno-register -Wno-invalid-offsetof
-DLINUX -D_LINUX -DPOSIX -DGNUC -DHAVE_STDINT_H -DRAD_TELEMETRY_DISABLED -DCOMPILER_GCC
-fdelayed-template-parsing -ffunction-sections -fdata-sections -Wl,--gc-sections'''.split()
flags += [f"-DSE_{m['define']}={m['code']}" for m in manifests]
flags += [f"-DSOURCE_ENGINE={bms['code']}"] + ['-D'+d for d in bms['linux']['defines']]
includes = ['extension', 'extension/sourcesdk', 'extension/sourcesdk/NextBot', 'extension/sourcesdk/NextBot/Path',
            'extension/natives', 'extension/shared', mm+'/core', mm+'/core/sourcehook']
includes += [sm+'/'+d for d in 'public public/amtl public/amtl/amtl public/extensions sourcepawn/include public/safetyhook/include public/safetyhook/zydis'.split()]
includes += [sdk+'/'+d for d in bms['include_paths']+['game/server']]
flags += ['-I'+d for d in includes]
builder = Path('extension/AMBuilder').read_text()
common = builder.split('project.sources = [')[1].split(']')[0]
game = builder.split("elif sdk_name == 'bms':")[1].split(']')[0]
sources = ['extension/'+s for s in re.findall(r"^\s*'([^']+\.cpp)'", common+game, re.M)]
sources += [sm+'/public/smsdk_ext.cpp', sm+'/public/CDetour/detours.cpp', mm+'/support/linux-bms/finalize.cpp']
sources += [sm+'/public/safetyhook/src/'+s+'.cpp' for s in ('allocator','inline_hook','utility','os.linux')]
sources += [sdk+'/tier1/'+s+'.cpp' for s in 'interface convar tier1 strtools KeyValues utlbuffer utlstring utlsymbol characterset bitbuf'.split()]
sources += [sdk+'/mathlib/'+s+'.cpp' for s in ('mathlib_base','sse','sseconst','color_conversion')]
# The SDK's mempool.cpp expects the unqualified max from the Windows headers.
pool = work/'mempool.cpp'
pool.write_text('#include <algorithm>\nusing std::max;\n#include <tier1/mempool.cpp>\n')
flags.append('-I'+sdk)
sources.append(pool.as_posix())
script = work/'exports.map'
script.write_text('{ global: GetSMExtAPI; CreateInterface_MMS; local: *; };\n')
binary = work/'cbasenpc.ext.2.bms.so'
with (work/'build.log').open('wb') as log:
    subprocess.run([args.zig,'cc','-I'+sm+'/public/safetyhook/zydis',*target,'-c',sm+'/public/safetyhook/zydis/Zydis.c','-o',work/'zydis.o'],check=True,stdout=log,stderr=-2)
    subprocess.run([args.zig,'c++',*target,*flags,*sources,work/'zydis.o','-Wl,--version-script='+script.as_posix(),
                    '-ldl','-lpthread','-lrt','-lm','-o',binary],check=True,stdout=log,stderr=-2)
with zipfile.ZipFile(work/'cbasenpc-bms-linux-x86.zip','w',zipfile.ZIP_DEFLATED) as archive:
    archive.write(binary,'addons/sourcemod/extensions/'+binary.name)
    archive.write('gamedata/cbasenpc.txt','addons/sourcemod/gamedata/cbasenpc.txt')
print(binary)
