# Studio's plugin SDK resolves these services from the executable.
if [[ ${AZORA_MODE:-studio} == studio ]]; then
    llvm-dlltool -m i386:x86-64 -d "$root/windows/studio.def" -l "$build/studio.lib"
    {
        echo '.section .drectve,"yn"'
        while read -r name; do
            printf '.ascii " -export:%s "\n' "$name"
        done < <(tail -n +3 "$root/windows/studio.def")
    } > "$build/exports.s"
    clang -target x86_64-w64-windows-gnu -c "$build/exports.s" -o "$build/exports.obj"
    exports=("$build/exports.obj")
else
    exports=()
fi
