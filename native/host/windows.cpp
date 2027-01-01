#define NOMINMAX
#include <windows.h>
#include <psapi.h>
#include <shlobj.h>
#include <io.h>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <vector>
#include <string>
namespace fs = std::filesystem;
using namespace std;
extern "C" {
#include "azora_studio_host.h"
#include "host_common.inc"
}

double azs_monotonic_seconds() {
    LARGE_INTEGER ticks, rate;
    QueryPerformanceCounter(&ticks);
    QueryPerformanceFrequency(&rate);
    return double(ticks.QuadPart) / rate.QuadPart;
}
double azs_wall_seconds() {
    FILETIME t;
    GetSystemTimeAsFileTime(&t);
    return (double(t.dwHighDateTime)*4294967296.0+t.dwLowDateTime)*1e-7-11644473600.0;
}
int64_t azs_peak_memory_bytes() {
    PROCESS_MEMORY_COUNTERS info{};
    return GetProcessMemoryInfo(GetCurrentProcess(), &info, sizeof info) ? info.PeakWorkingSetSize : 0;
}
void azs_wait_tick() { Sleep(1); }
int azs_set_environment(const char *key,const char *value) {
    return key && value && _putenv_s(key,value)==0;
}

static fs::path absolutePath(const char *name) {
    auto path = fs::u8path(name ? name : "");
    if (!path.is_absolute() || path.root_name().native().size()!=2) throw runtime_error("Drive path required");
    return path.lexically_normal();
}
static void checkPath(const fs::path &path) {
    auto attrs = GetFileAttributesW(path.c_str());
    if (attrs==INVALID_FILE_ATTRIBUTES) {
        if (GetLastError()==ERROR_FILE_NOT_FOUND || GetLastError()==ERROR_PATH_NOT_FOUND) return;
        throw runtime_error("Cannot inspect path");
    }
    if (attrs & FILE_ATTRIBUTE_REPARSE_POINT) throw runtime_error("Links and junctions are unsupported");
}
static fs::path resolve(int64_t id,const char *relative) {
    auto slot=get(id,PROJECT);
    if (!slot || !relative || strpbrk(relative,"\\:*?\"<>|") || *relative=='/')
        throw runtime_error("Invalid project path");
    auto path=absolutePath(slot->text);
    if (!strcmp(relative,".")) relative="";
    checkPath(path);
    for (auto part: fs::u8path(relative)) {
        auto name=part.native();
        if (name.empty() || name.back()=='.' || name.back()==' ') throw runtime_error("Invalid path component");
        path/=part;
        checkPath(path);
    }
    return path;
}
#define FAILED_IO catch(const exception &e) { return fail(e.what()); }
int64_t azs_project_open(const char *root,int create) try {
    auto path=absolutePath(root);
    checkPath(path);
    if (create) {
        if (!fs::create_directory(path)) return fail("Project already exists");
        fs::create_directory(path/"src");
    }
    if (!fs::is_directory(path)) return fail("Missing project directory");
    auto id=allocate(PROJECT);
    if (id) {
        auto s=get(id,PROJECT);
        s->text=_strdup(root);
        if (!s->text) { release(s); return fail("Out of memory"); }
    }
    return id;
} FAILED_IO
int64_t azs_project_read(int64_t id,const char *name) try {
    auto path=resolve(id,name);
    ifstream input(path,ios::binary|ios::ate);
    auto size=input.tellg();
    if (size<0 || size>MAX_SOURCE) return fail("Missing or oversized source");
    auto b=azs_buffer_allocate(int(size));
    if (b && !input.seekg(0).read(get(b,BUFFER)->text,size)) {
        azs_buffer_close(b);
        return fail("Read failed");
    }
    return b;
} FAILED_IO
int azs_project_write(int64_t id,const char *name,int64_t buffer) try {
    auto slot=get(buffer,BUFFER);
    if(!slot || !name || !*name) return fail("Invalid write");
    auto path=resolve(id,name);
    auto temp=path;
    temp+=L".tmp-"+to_wstring(GetCurrentProcessId())+L"-"+to_wstring(++temp_sequence);
    HANDLE f=CreateFileW(temp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(f==INVALID_HANDLE_VALUE) return fail("Cannot create temporary file");
    DWORD written=0;
    bool ok=WriteFile(f,slot->text,DWORD(slot->size),&written,nullptr) && written==slot->size && FlushFileBuffers(f);
    CloseHandle(f);
    if(ok && MoveFileExW(temp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) return 1;
    DeleteFileW(temp.c_str());
    return fail("Cannot save file");
} FAILED_IO
int64_t azs_project_file_stamp(int64_t id,const char *name) try {
    auto p=resolve(id,name);
    return fs::is_regular_file(p) ? fs::last_write_time(p).time_since_epoch().count() ^ fs::file_size(p) : 0;
} FAILED_IO
int azs_project_make_dir(int64_t id,const char *name) try {
    auto path=resolve(id,name);
    return fs::create_directory(path) || fs::is_directory(path);
} FAILED_IO
int64_t azs_project_list(int64_t id,const char *name) try {
    vector<string> rows;
    for(auto &e:fs::directory_iterator(resolve(id,name))) {
        auto n=e.path().filename().u8string();
        if(n[0]=='.' || GetFileAttributesW(e.path().c_str())&FILE_ATTRIBUTE_REPARSE_POINT) continue;
        rows.push_back((e.is_directory()?"d ":"f ")+n+"\n");
    }
    sort(rows.begin(),rows.end(),[](auto &a,auto &b){return _stricmp(a.c_str(),b.c_str())<0;});
    string text;
    for(auto &row:rows) text+=row;
    return azs_buffer_new(text.c_str());
} FAILED_IO

static void copyTree(fs::path from,fs::path to,int depth=0) {
    if(depth>64) throw runtime_error("Template nesting too deep");
    checkPath(from);
    checkPath(to);
    fs::create_directories(to);
    for(auto &entry:fs::directory_iterator(from)) {
        auto name=entry.path().filename();
        if(name.native()[0]=='.' || name=="build") continue;
        checkPath(entry.path());
        checkPath(to/name);
        if(entry.is_directory()) copyTree(entry.path(),to/name,depth+1);
        else fs::copy_file(entry.path(),to/name);
    }
}
int azs_copy_tree(const char *from,const char *to) try {
    copyTree(absolutePath(from),absolutePath(to));
    return 1;
} FAILED_IO
int azs_project_from_template_with_entry(const char *root,const char *src,const char *manifest,const char *entry) try {
    auto dest=absolutePath(root);
    auto stage=dest.parent_path()/(L".azora-"+to_wstring(GetCurrentProcessId())+L"-"+to_wstring(++temp_sequence));
    if(fs::exists(dest) || !fs::create_directory(stage)) return fail("Project already exists");
    try {
        copyTree(absolutePath(src),stage);
        auto h=azs_project_open(stage.u8string().c_str(),0);
        auto b=h?azs_project_read(h,entry):0;
        if(h) azs_project_close(h);
        if(!b) throw runtime_error("Missing template entry");
        azs_buffer_close(b);
        auto path=stage/"azora.azon";
        if((manifest && *manifest) || !fs::exists(path)) {
            ofstream out(path);
            if(manifest && *manifest) out<<manifest;
            else out<<"{\"project\":{\"name\":\""<<dest.filename().u8string()<<"\",\"version\":\"0.1.0\",\"entry\":\"main.az\",\"src\":\"src\",\"targets\":[\"llvm\"]}}";
            out<<endl;
            out.close();
            if(!out) throw runtime_error("Manifest write failed");
        }
        fs::rename(stage,dest);
    } catch(...) { fs::remove_all(stage); throw; }
    return 1;
} FAILED_IO

// Quote a single CRT argument, including backslashes before the final quote.
static wstring quote(const char *arg) {
    wstring out=L"\"";
    unsigned slash=0;
    for(auto c:fs::u8path(arg).wstring()) {
        if(c==L'\\') { ++slash; continue; }
        out.append(c==L'"'?2*slash+1:slash,L'\\');
        slash=0;
        out+=c;
    }
    return out.append(2*slash,L'\\')+L"\"";
}
struct Owned {
    HANDLE value=nullptr;
    ~Owned(){ if(value && value!=INVALID_HANDLE_VALUE) CloseHandle(value); }
    HANDLE take(){auto h=value; value=nullptr; return h;}
};
static int64_t launch(const char *exe,const char *dir,vector<const char*> args,
                      const char *log="",const char *input="") try {
    auto program=absolutePath(exe);
    auto cwd=dir && *dir?absolutePath(dir):fs::current_path();
    wstring command=quote(exe);
    for(auto a:args) command+=L" "+quote(a);
    SECURITY_ATTRIBUTES sa{sizeof sa,nullptr,TRUE};
    Owned reader,writer,in,job;
    if (*log) {
        writer.value=CreateFileW(absolutePath(log).c_str(),GENERIC_WRITE,FILE_SHARE_READ,&sa,CREATE_ALWAYS,0,nullptr);
        if(writer.value==INVALID_HANDLE_VALUE) return fail("Cannot open log");
    } else if(!CreatePipe(&reader.value,&writer.value,&sa,0) ||
              !SetHandleInformation(reader.value,HANDLE_FLAG_INHERIT,0)) return fail("Cannot create pipe");
    in.value=CreateFileW(*input?absolutePath(input).c_str():L"NUL",GENERIC_READ,FILE_SHARE_READ,&sa,OPEN_EXISTING,0,nullptr);
    if(in.value==INVALID_HANDLE_VALUE) return fail("Cannot open input");
    job.value=CreateJobObjectW(nullptr,nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags=JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if(!job.value || !SetInformationJobObject(job.value,JobObjectExtendedLimitInformation,&limits,sizeof limits))
        return fail("Cannot create job");
    STARTUPINFOW si{};
    si.cb=sizeof si;
    si.dwFlags=STARTF_USESTDHANDLES;
    si.hStdInput=in.value;
    si.hStdOutput=si.hStdError=writer.value;
    PROCESS_INFORMATION pi{};
    auto id=allocate(PROCESS);
    if(!id) return 0;
    auto s=get(id,PROCESS);
    s->text=(char*)calloc(MAX_OUTPUT+1,1);
    if(!s->text || !CreateProcessW(program.c_str(),command.data(),nullptr,nullptr,TRUE,
            CREATE_NO_WINDOW|CREATE_SUSPENDED,nullptr,cwd.c_str(),&si,&pi)) {
        release(s);
        return fail("Could not start tool");
    }
    Owned thread{pi.hThread},process{pi.hProcess};
    if(!AssignProcessToJobObject(job.value,pi.hProcess) || ResumeThread(pi.hThread)==DWORD(-1)) {
        TerminateProcess(pi.hProcess,1);
        release(s);
        return fail("Could not start child job");
    }
    s->pid=pi.dwProcessId;
    s->child=process.take();
    s->output=reader.take();
    s->job=job.take();
    return id;
} FAILED_IO
int64_t azs_process_start(const char *exe,const char *dir,const char *a,const char *b) {
    return launch(exe,dir,{a,b});
}
static void drain(Slot *s) {
    DWORD n;
    char data[8192];
    while(s->output && PeekNamedPipe(s->output,nullptr,0,nullptr,&n,nullptr) && n &&
          ReadFile(s->output,data,min<DWORD>(sizeof data,n),&n,nullptr) && n) {
        size_t count=min<size_t>(MAX_OUTPUT-s->size,n);
        memcpy(s->text+s->size,data,count);
        s->size+=count;
    }
}
int azs_process_poll(int64_t id) {
    auto s=get(id,PROCESS);
    if(!s) return -3;
    drain(s);
    if(WaitForSingleObject(s->child,0)==WAIT_TIMEOUT) return -1;
    DWORD status;
    if(!GetExitCodeProcess(s->child,&status)) return -3;
    drain(s);
    s->done=1;
    return int(status&0x7fffffff);
}
int azs_process_pid(int64_t id) {
    auto s=get(id,PROCESS);
    return s && !s->done?s->pid:0;
}
const char *azs_process_output(int64_t id) {
    auto s=get(id,PROCESS);
    return s && s->text?s->text:"";
}
int azs_process_cancel(int64_t id) {
    auto s=get(id,PROCESS);
    return s && (s->done || TerminateJobObject(s->job,137));
}
int azs_process_close(int64_t id) {
    auto s=get(id,PROCESS);
    if(!s) return 0;
    if(s->job) CloseHandle(s->job);
    CloseHandle(s->child);
    if(s->output) CloseHandle(s->output);
    release(s);
    return 1;
}
static int64_t engine(const char *project,const char *action,const char *device="") {
    auto python=azs_environment("AZORA_ENGINE_PYTHON");
    if(*python && string(action)!="android")
        return launch(python,project,{"-I","-B",azs_environment("AZORA_ENGINE_DRIVER"),project,action});
    auto bash=azs_environment("AZORA_BASH");
    if(!*bash || GetFileAttributesW(fs::u8path(bash).c_str())==INVALID_FILE_ATTRIBUTES)
        return fail("Run Setup.cmd to install project build tools");
    return launch(bash,project,
        {azs_environment("AZORA_STUDIO_ENGINE_SCRIPT"),project,action,device});
}
int64_t azs_engine_process_start(const char *compiler,const char *project,const char *action) {
    if(!azs_set_environment("AZORA_COMPILER_BIN",compiler)) return 0;
    return engine(project,action);
}
int64_t azs_android_process_start(const char *compiler,const char *project,const char *device) {
    if(!azs_set_environment("AZORA_COMPILER_BIN",compiler)) return 0;
    return engine(project,"android",device);
}
extern "C" int64_t azs_shader_process_start(const char *project) { return engine(project,"shaders"); }

extern "C" {
int64_t azs_tool(const char *exe,const char *dir,const char **argv,const char *log,const char *input) {
    vector<const char*> args;
    while(*argv) args.push_back(*argv++);
    return launch(exe,dir,args,log,input);
}
int64_t azs_library(const char *path) try {
    return (int64_t)LoadLibraryW(absolutePath(path).c_str());
} FAILED_IO
int64_t azs_symbol_address(int64_t lib,const char *symbol) {
    return (int64_t)GetProcAddress((HMODULE)lib,symbol);
}
void azs_unload(int64_t lib) { if(lib) FreeLibrary((HMODULE)lib); }
int azs_ensure(const char *path) try {
    auto p=absolutePath(path);
    return fs::create_directories(p) || fs::is_directory(p);
} FAILED_IO
const char *azs_choose(const char *title) {
    static string path;
    path.clear();
    auto hr=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    IFileOpenDialog *dialog=nullptr;
    if(SUCCEEDED(CoCreateInstance(CLSID_FileOpenDialog,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&dialog)))) {
        dialog->SetOptions(FOS_PICKFOLDERS|FOS_FORCEFILESYSTEM|FOS_PATHMUSTEXIST);
        dialog->SetTitle(fs::u8path(title).c_str());
        IShellItem *item=nullptr;
        if(SUCCEEDED(dialog->Show(nullptr)) && SUCCEEDED(dialog->GetResult(&item))) {
            PWSTR name=nullptr;
            if(SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH,&name))) {
                path=fs::path(name).generic_u8string();
                CoTaskMemFree(name);
            }
            item->Release();
        }
        dialog->Release();
    }
    if(SUCCEEDED(hr)) CoUninitialize();
    return path.c_str();
}
// Remaining optional Cocoa integrations see an unavailable class on SDL.
int64_t objc_getClass(const char*) { return 0; }
int64_t sel_registerName(const char*) { return 0; }
int64_t objc_msgSend(int64_t,...) { return 0; }
int64_t objc_autoreleasePoolPush() { return 0; }
void objc_autoreleasePoolPop(int64_t) {}
int64_t objc_allocateClassPair(int64_t,...) { return 0; }
void objc_registerClassPair(int64_t) {}
int class_addMethod(int64_t,...) { return 0; }
int64_t az_send_quad(int64_t,...) { return 0; }
int64_t az_send_quad_i3(int64_t,...) { return 0; }
int64_t az_send_pair(int64_t,...) { return 0; }
int64_t az_send_f1(int64_t,...) { return 0; }
}

#include <commctrl.h>
#include <set>
#include <deque>
#include <map>
static set<fs::path> temporary;
static deque<int> choices;
static LRESULT CALLBACK menuProc(HWND window,UINT message,WPARAM wp,LPARAM lp,UINT_PTR id,DWORD_PTR) {
    if(message==WM_COMMAND && !lp && LOWORD(wp)>=1000) {
        choices.push_back(LOWORD(wp)-1000);
        return 0;
    }
    if(message==WM_NCDESTROY) RemoveWindowSubclass(window,menuProc,id);
    return DefSubclassProc(window,message,wp,lp);
}
extern "C" {
int azs_menu_begin() {
    HWND w=GetActiveWindow();
    return w && SetWindowSubclass(w,menuProc,1,0) && SetMenu(w,CreateMenu());
}
void azs_menu_add(const char *group,const char *label,int index) {
    static map<string,HMENU> menus;
    HWND w=GetActiveWindow();
    if(index==0) menus.clear();
    auto &sub=menus[group];
    if(!sub) {
        sub=CreatePopupMenu();
        AppendMenuW(GetMenu(w),MF_POPUP,(UINT_PTR)sub,fs::u8path(group).c_str());
    }
    AppendMenuW(sub,MF_STRING,1000+index,fs::u8path(label).c_str());
    DrawMenuBar(w);
}
int azs_menu_next() {
    if(choices.empty()) return -1;
    auto i=choices.front();
    choices.pop_front();
    return i;
}
const char *azs_name(const char *initial) {
    static string name;
    name.clear();
    wchar_t file[512]={};
    MultiByteToWideChar(CP_UTF8,0,initial,-1,file,512);
    OPENFILENAMEW dialog{};
    dialog.lStructSize=sizeof dialog;
    dialog.hwndOwner=GetActiveWindow();
    dialog.lpstrTitle=L"Project name (created in the location selected in Studio)";
    dialog.lpstrFile=file;
    dialog.nMaxFile=512;
    dialog.Flags=OFN_NOCHANGEDIR|OFN_EXPLORER|OFN_PATHMUSTEXIST;
    if(GetSaveFileNameW(&dialog)) name=fs::path(file).filename().u8string();
    return name.c_str();
}
double azs_stamp(const char *root) try {
    double latest=0;
    for(auto it=fs::recursive_directory_iterator(absolutePath(root));it!=fs::recursive_directory_iterator();++it) {
        auto n=it->path().filename();
        if(n.native()[0]=='.' || n=="build" || GetFileAttributesW(it->path().c_str())&FILE_ATTRIBUTE_REPARSE_POINT)
            it.disable_recursion_pending();
        else if(it->is_regular_file()) latest=max(latest,chrono::duration<double>(it->last_write_time().time_since_epoch()).count()+2e10);
    }
    return latest;
} FAILED_IO
const char *azs_temp(const char *root,const char *purpose) try {
    static string result;
    auto path=absolutePath(root)/(".azora-"+to_string(GetCurrentProcessId())+"-"+to_string(++temp_sequence));
    if(!fs::create_directory(path)) return "";
    temporary.insert(path);
    result=path.generic_u8string();
    return result.c_str();
} catch(...) {return "";}
void azs_cleanup(const char *path) try {
    auto p=absolutePath(path);
    if(temporary.erase(p)) fs::remove_all(p);
} catch(...) {fail("Cannot remove staging directory");}
}

// The launcher accepts unpacked, versioned Windows distributions.
static string packageVersion(const fs::path &root) {
    checkPath(root);
    for(auto leaf:{"azora-studio.exe","SDL2.dll","studio-version","shaders/spirv/scene.spv.stamp","resources/azora-logo.png"}) {
        checkPath(root/leaf);
        if(!fs::is_regular_file(root/leaf)) return {};
    }
    string version;
    ifstream(root/"studio-version")>>version;
    if(version.empty() || version.size()>80 || !isdigit((unsigned char)version.front()) ||
       version.find_first_not_of("0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.+-_")!=string::npos ||
       version.back()=='.') return {};
    return version;
}
int64_t azs_studio_version(const char *root) try {
    auto version=packageVersion(absolutePath(root));
    return version.empty()?0:azs_buffer_new(version.c_str());
} FAILED_IO
int azs_studio_build(const char *root) try {
    int build=0;
    ifstream(absolutePath(root)/"studio-build")>>build;
    return max(0,build);
} FAILED_IO
int azs_studio_install(const char *root,const char *library) try {
    auto source=absolutePath(root),base=absolutePath(library);
    auto version=packageVersion(source);
    if(version.empty()) return fail("Select the extracted Windows Studio folder");
    auto relative=base.lexically_relative(source);
    if(!relative.empty() && *relative.begin()!="..") return fail("Choose a package outside the library");
    auto target=base/version;
    if(fs::exists(target)) return fail("Version already installed");
    string stage=azs_temp(library,"install");
    if(stage.empty()) return fail("Cannot stage installation");
    try {
        auto folder=absolutePath(stage.c_str());
        copyTree(source,folder);
        if(packageVersion(folder)!=version) throw runtime_error("Incomplete package");
        fs::rename(folder,target);
        temporary.erase(folder);
        return 1;
    } catch(...) {azs_cleanup(stage.c_str());throw;}
} FAILED_IO
int64_t azs_studio_start(const char *program) try {
    auto exe=absolutePath(program),root=exe.parent_path();
    if(exe.filename()!="azora-studio.exe" || packageVersion(root).empty()) return fail("Invalid Studio package");
    auto command=quote(program);
    auto id=allocate(PROCESS);
    if(!id) return 0;
    auto s=get(id,PROCESS);
    STARTUPINFOW si{};
    si.cb=sizeof si;
    PROCESS_INFORMATION pi{};
    map<string,string> previous;
    auto configure=[&](const char *key,const char *relative) {
        auto path=root/relative;
        if(!fs::exists(path)) return;
        previous[key]=azs_environment(key);
        azs_set_environment(key,path.generic_u8string().c_str());
    };
    configure("AZORA_STUDIO_RESOURCES","resources");
    configure("AZORA_SHADER_DIR","shaders");
    configure("AZORA_NATIVE_COMPILER","azora.exe");
    configure("AZORA_COMPILER_BIN","azora.exe");
    configure("AZORA_STUDIO_IMPORT_LIB","studio.lib");
    configure("AZORA_STUDIO_ENGINE_SCRIPT","engine.sh");
    configure("AZORA_ENGINE_PYTHON","llvm/python/bin/python.exe");
    configure("AZORA_ENGINE_DRIVER","engine/tools/windows-build.py");
    configure("AZORA_GLSLANG","glslang.exe");
    configure("AZORA_CLANG","llvm/bin/clang.exe");
    configure("AZORA_ENGINE_HOME","engine");
    bool ok=CreateProcessW(exe.c_str(),command.data(),nullptr,nullptr,FALSE,0,nullptr,root.c_str(),&si,&pi);
    for(auto &entry:previous) azs_set_environment(entry.first.c_str(),entry.second.c_str());
    if(!ok) {release(s);return fail("Cannot launch Studio");}
    CloseHandle(pi.hThread);
    s->child=pi.hProcess;
    s->pid=pi.dwProcessId;
    s->independent=1;
    return id;
} FAILED_IO
// Release downloads run in a cancellable child. A version is visible only
// after its signed catalog, archive and local version markers agree.
int64_t azs_release_stage(const char *library) {
    auto path=azs_temp(library,"release");
    return *path?azs_buffer_new(path):fail("Could not stage Windows release");
}
int64_t azs_release_process_start(const char*,const char *action,const char *url,const char *stage,
                                  const char *version,const char *digest,const char*) try {
    if(strlen(azs_environment("AZORA_WINDOWS_SIGNER_SHA256"))!=64)
        return fail("Configure the Windows catalog signer first");
    if(strcmp(action,"catalog") && (strcmp(action,"install") || !temporary.count(absolutePath(stage))))
        return fail("Invalid Windows release operation");
    wchar_t system[MAX_PATH];
    if(!GetSystemDirectoryW(system,MAX_PATH)) return fail("Cannot locate PowerShell");
    auto exe=(fs::path(system)/"WindowsPowerShell/v1.0/powershell.exe").u8string();
    auto root=absolutePath(azs_environment("AZORA_STUDIO_RESOURCES")).parent_path();
    auto script=(root/"Release.ps1").u8string();
    return launch(exe.c_str(),root.u8string().c_str(),{"-NoProfile","-NonInteractive","-File",script.c_str(),
        action,url,stage,version,digest});
} FAILED_IO
void azs_release_discard(const char *stage) {azs_cleanup(stage);}
int azs_release_publish(const char *stage,const char *version,int build) try {
    auto folder=absolutePath(stage);
    if(!temporary.count(folder)) return fail("Unknown release staging directory");
    auto source=folder/"package";
    auto verified=packageVersion(source);
    if(verified.empty() || verified!=version || build<=0 || azs_studio_build(source.u8string().c_str())!=build)
        return fail("The downloaded version or build does not match the catalog");
    auto target=folder.parent_path()/verified;
    auto previous=folder/"previous";
    if(fs::exists(target)) {
        if(packageVersion(target)!=verified || azs_studio_build(target.u8string().c_str())>=build)
            return fail("Cannot replace this Windows installation");
        fs::rename(target,previous);
    }
    try {fs::rename(source,target);}
    catch(...) {
        if(fs::exists(previous)) {
            // Preserve the prior build if restoration itself fails.
            temporary.erase(folder);
            fs::rename(previous,target);
            temporary.insert(folder);
        }
        throw;
    }
    return 1;
} FAILED_IO

// The editor owns the mapping until the child has exited. The child's
// offscreen swapchain publishes BGRA8, Vulkan texture format 80.
extern "C" {
int64_t gfxCreateTexture(int64_t,int64_t);
int64_t gfxTexture2D(int64_t,int64_t,int64_t,int64_t);
int64_t gfxUploadRegion(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t);
int64_t gfxRelease(int64_t);
struct Viewport {
    HANDLE mapping;
    unsigned char *data;
    int64_t texture,number;
    int width,height;
};
int64_t azs_view_create(const char *name) {
    auto h=CreateFileMappingA(INVALID_HANDLE_VALUE,nullptr,PAGE_READWRITE,0,125845504,name);
    if(!h) return 0;
    if(GetLastError()==ERROR_ALREADY_EXISTS) { CloseHandle(h); return 0; }
    auto data=(unsigned char*)MapViewOfFile(h,FILE_MAP_ALL_ACCESS,0,0,125845504);
    if(!data) {CloseHandle(h);return 0;}
    ((LONG*)data)[0]=1095389253;
    ((LONG*)data)[1]=1;
    return (int64_t)new Viewport{h,data};
}
int64_t azs_view_data(int64_t handle) {return handle?(int64_t)((Viewport*)handle)->data:0;}
void azs_view_close(int64_t handle) {
    auto view=(Viewport*)handle;
    if(!view) return;
    if(view->texture) gfxRelease(view->texture);
    UnmapViewOfFile(view->data);
    CloseHandle(view->mapping);
    delete view;
}
int64_t azs_view_texture(int64_t handle) {
    auto v=(Viewport*)handle;
    if(!v) return 0;
    auto p=v->data;
    auto lock=(LONG*)(p+112);
    if(InterlockedCompareExchange(lock,1,0)) return v->texture;
    int64_t number=*(int64_t*)(p+16);
    auto info=(LONG*)(p+24);
    int w=info[0],h=info[1],slot=info[3];
    if(number>v->number && w>0 && w<=4096 && h>0 && h<=2560 && slot>=0 && slot<3 && info[2]==4*w) {
        if(w!=v->width || h!=v->height || !v->texture) {
            if(v->texture) gfxRelease(v->texture);
            v->texture=gfxCreateTexture(0,gfxTexture2D(80,w,h,0));
            v->width=w;
            v->height=h;
        }
        if(v->texture) {
            gfxUploadRegion(v->texture,0,0,0,w,h,1,0,(int64_t)(p+16384+slot*41943040),w*4);
            v->number=number;
        }
    }
    InterlockedExchange(lock,0);
    return v->texture;
}
}

static HWND assistant, transcript, promptBox, statusLine, effort, submitButton, applyButton;
static int firstChoice;
static LRESULT CALLBACK assistantProc(HWND w,UINT msg,WPARAM wp,LPARAM lp) {
    if(msg==WM_CLOSE) {ShowWindow(w,SW_HIDE);return 0;}
    if(msg==WM_COMMAND && LOWORD(wp)>=1 && LOWORD(wp)<=4 && HIWORD(wp)==BN_CLICKED) {
        choices.push_back(firstChoice+LOWORD(wp)-1);
        return 0;
    }
    return DefWindowProcW(w,msg,wp,lp);
}
static wstring wideText(const char *text) {
    auto n=MultiByteToWideChar(CP_UTF8,0,text,-1,nullptr,0);
    if(!n) return {};
    wstring out(n,0);
    MultiByteToWideChar(CP_UTF8,0,text,-1,out.data(),n);
    out.resize(n-1);
    return out;
}
static HWND control(const wchar_t *cls,const wchar_t *text,DWORD style,int x,int y,int w,int h,int id=0) {
    HWND item=CreateWindowExW(0,cls,text,WS_CHILD|WS_VISIBLE|style,x,y,w,h,assistant,(HMENU)(intptr_t)id,GetModuleHandleW(nullptr),nullptr);
    SendMessageW(item,WM_SETFONT,(WPARAM)GetStockObject(DEFAULT_GUI_FONT),TRUE);
    return item;
}
extern "C" int64_t azs_chat(int op,int param,const char *text) {
    switch(op) {
    case 0:
        if(!assistant) {
            firstChoice=param;
            WNDCLASSW cls{};
            cls.hInstance=GetModuleHandleW(nullptr);
            cls.lpszClassName=L"AzoraAssistant";
            cls.lpfnWndProc=assistantProc;
            cls.hCursor=LoadCursorW(nullptr,MAKEINTRESOURCEW(32512));
            cls.hbrBackground=(HBRUSH)(COLOR_BTNFACE+1);
            RegisterClassW(&cls);
            assistant=CreateWindowW(cls.lpszClassName,L"Azora Studio - ChatGPT",WS_CAPTION|WS_SYSMENU,
                CW_USEDEFAULT,CW_USEDEFAULT,580,620,GetActiveWindow(),nullptr,cls.hInstance,nullptr);
            if(!assistant) return 0;
            control(L"STATIC",L"Send shares this conversation and selected object details with Codex.\r\nReview proposed changes before applying them. Account billing may apply.",0,14,12,540,40);
            transcript=control(L"EDIT",L"",WS_VSCROLL|WS_BORDER|ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL,14,54,530,334);
            promptBox=control(L"EDIT",L"",WS_BORDER|ES_MULTILINE|ES_AUTOVSCROLL,14,398,424,60);
            submitButton=control(L"BUTTON",L"Send",0,446,398,98,60,1);
            control(L"BUTTON",L"New chat",0,14,470,98,32,2);
            control(L"BUTTON",L"Cancel",0,118,470,90,32,3);
            applyButton=control(L"BUTTON",L"Apply changes",0,400,470,144,32,4);
            EnableWindow(applyButton,FALSE);
            effort=control(L"COMBOBOX",L"",CBS_DROPDOWNLIST,226,474,158,150);
            for(auto label:{L"Medium",L"High",L"XHigh"}) SendMessageW(effort,CB_ADDSTRING,0,(LPARAM)label);
            SendMessageW(effort,CB_SETCURSEL,0,0);
            statusLine=control(L"STATIC",L"",0,14,518,530,50);
        }
        ShowWindow(assistant,SW_SHOW);
        SetForegroundWindow(assistant);
        SetFocus(promptBox);
        return (int64_t)assistant;
    case 1: SetWindowTextW(statusLine,wideText(text).c_str()); break;
    case 2: {
        wstring lines;
        for(auto c:wideText(text)) {if(c=='\n') lines+=L'\r';lines+=c;}
        SetWindowTextW(transcript,lines.c_str());
        SendMessageW(transcript,EM_SETSEL,lines.size(),lines.size());
        SendMessageW(transcript,EM_SCROLLCARET,0,0);
        break;
    }
    case 3: EnableWindow(submitButton,param); break;
    case 4: EnableWindow(applyButton,param); break;
    case 5: SetWindowTextW(promptBox,L""); break;
    case 6: return SendMessageW(effort,CB_GETCURSEL,0,0);
    case 7: if(assistant) DestroyWindow(assistant);assistant=nullptr;break;
    }
    return 0;
}
extern "C" const char *azs_prompt() {
    static string value;
    wstring s(GetWindowTextLengthW(promptBox)+1,0);
    auto len=GetWindowTextW(promptBox,s.data(),int(s.size()));
    value.resize(WideCharToMultiByte(CP_UTF8,0,s.data(),len,nullptr,0,nullptr,nullptr));
    WideCharToMultiByte(CP_UTF8,0,s.data(),len,value.data(),int(value.size()),nullptr,nullptr);
    return value.c_str();
}
extern "C" int azs_exists(const char *path) try {return fs::exists(absolutePath(path));} FAILED_IO
extern "C" int azs_recycle(const char *path) try {
    auto item=absolutePath(path).make_preferred().wstring();
    item.push_back(0);
    SHFILEOPSTRUCTW op{};
    op.wFunc=FO_DELETE;
    op.pFrom=item.c_str();
    op.fFlags=FOF_ALLOWUNDO|FOF_WANTNUKEWARNING;
    return SHFileOperationW(&op)==0 && !op.fAnyOperationsAborted;
} FAILED_IO
extern "C" int azs_device_menu(const char *items) {
    auto menu=CreatePopupMenu();
    int index=0;
    string list(items);
    size_t start=0,end;
    while((end=list.find('\n',start))!=string::npos) {
        AppendMenuW(menu,MF_STRING,++index,wideText(list.substr(start,end-start).c_str()).c_str());
        start=end+1;
    }
    POINT point;
    GetCursorPos(&point);
    int choice=TrackPopupMenu(menu,TPM_RETURNCMD,point.x,point.y,0,GetActiveWindow(),nullptr);
    DestroyMenu(menu);
    return choice-1;
}
