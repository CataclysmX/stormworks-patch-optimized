#!/bin/bash
# stwpatch installer for the Steam (Proton) Stormworks install.
#   ./install.sh install | uninstall | status
set -e
GAME="${STORMWORKS_DIR:-$HOME/.local/share/Steam/steamapps/common/Stormworks}"
HERE="$(cd "$(dirname "$0")" && pwd)"


# Up to v1.2.2 the client loaded stwpatch as a proxy OpenAL64.dll (original kept as OpenAL64_orig.dll).
# The December 2026 game update dropped OpenAL (audio built into the exe): that proxy is never loaded
# any more. Put the original back, or remove a proxy left without it.
openal_cleanup() {
    if [ -f "$GAME/OpenAL64_orig.dll" ]; then
        if [ "$(stat -c %s "$GAME/OpenAL64_orig.dll")" -lt 1000000 ]; then
            rm -f "$GAME/OpenAL64_orig.dll"                       # a copy of the old proxy
        else
            mv -f "$GAME/OpenAL64_orig.dll" "$GAME/OpenAL64.dll"
            echo "  OpenAL64.dll: original put back (the game no longer uses it, stwpatch now loads through opengl32.dll)"
            return 0
        fi
    fi
    if [ -f "$GAME/OpenAL64.dll" ] && [ "$(stat -c %s "$GAME/OpenAL64.dll")" -lt 1000000 ]; then
        rm -f "$GAME/OpenAL64.dll"
        echo "  removed the old OpenAL64.dll proxy"
    fi
}

# Proton loads its builtin opengl32 even when the game folder has one (plain Wine does not):
# per-exe DLL override in the game's prefix. user.reg is read by wineserver at start, so it is only
# edited while the game is closed. $1 = "native,builtin" to set it, empty to remove it.
wine_override() {
    local reg="$GAME/../../compatdata/573090/pfx/user.reg"
    if [ ! -f "$reg" ]; then
        [ -n "$1" ] && echo "  WARNING: no Proton prefix for the game yet: start it once, close it, then install again"
        return 0
    fi
    awk -v val="$1" -v now="$(date +%s)" '
        /^\[/ {
            if (pending) { print "\"opengl32\"=\"" val "\""; pending = 0 }
            h = tolower($0); insec = 0
            if (h ~ /^\[software\\\\wine\\\\appdefaults\\\\(stormworks64|server64)\.exe\\\\dlloverrides\]/) {
                insec = 1; seen[h ~ /stormworks64/ ? "stormworks64" : "server64"] = 1; pending = (val != "")
            }
            print; next
        }
        insec && /^"opengl32"=/ { next }
        pending && !/^#time=/ { print "\"opengl32\"=\"" val "\""; pending = 0 }
        { print }
        END {
            if (pending) print "\"opengl32\"=\"" val "\""
            if (val != "") {
                if (!seen["stormworks64"]) printf "\n[Software\\\\Wine\\\\AppDefaults\\\\stormworks64.exe\\\\DllOverrides] %d\n\"opengl32\"=\"%s\"\n", now, val
                if (!seen["server64"]) printf "\n[Software\\\\Wine\\\\AppDefaults\\\\server64.exe\\\\DllOverrides] %d\n\"opengl32\"=\"%s\"\n", now, val
            }
        }' "$reg" > "$reg.stwpatch.new"
    if cmp -s "$reg" "$reg.stwpatch.new"; then
        rm -f "$reg.stwpatch.new"
    else
        cp "$reg" "$reg.stwpatch.bak"
        mv "$reg.stwpatch.new" "$reg"
        [ -n "$1" ] && echo "  Proton: opengl32 override set for stormworks64.exe / server64.exe (prefix user.reg, backup user.reg.stwpatch.bak)" \
                    || echo "  Proton: opengl32 override removed"
    fi
}

# steam_api64.dll is SHA-1 checked by the game (anti-piracy): an older stwpatch proxied it.
# Put the original back if needed and remove the leftover copy.
steam_api_cleanup() {
    [ -f "$GAME/steam_api64_orig.dll" ] || return 0
    if [ "$(stat -c %s "$GAME/steam_api64.dll" 2>/dev/null || echo 0)" -lt 250000 ]; then
        mv -f "$GAME/steam_api64_orig.dll" "$GAME/steam_api64.dll"
        echo "  steam_api64.dll: original restored (the old proxy triggered the game's anti-piracy check)"
    else
        rm -f "$GAME/steam_api64_orig.dll"
        echo "  removed leftover steam_api64_orig.dll"
    fi
}

running() { grep -qil "^stormworks\|^server64" /proc/[0-9]*/comm 2>/dev/null; }

case "$1" in
install)
    running && { echo "close the game / server first"; exit 1; }
    make -s -C "$HERE/patch"
    steam_api_cleanup
    openal_cleanup
    # stormworks64.exe and server64.exe both import OPENGL32; the game ships no opengl32.dll
    cp "$HERE/patch/build/opengl32.dll" "$GAME/opengl32.dll"
    echo "  opengl32.dll added (game and dedicated server load stwpatch through it)"
    wine_override native,builtin
    if [ -f "$GAME/stwpatch.ini" ]; then
        # new options added, the user's values kept (tools/merge_ini.awk); previous file -> .bak
        awk -f "$HERE/tools/merge_ini.awk" "$GAME/stwpatch.ini" "$HERE/patch/stwpatch.ini" > "$GAME/stwpatch.ini.new"
        if sed 's/\r$//' "$GAME/stwpatch.ini" | cmp -s - "$GAME/stwpatch.ini.new"; then
            rm -f "$GAME/stwpatch.ini.new"
        else
            cp "$GAME/stwpatch.ini" "$GAME/stwpatch.ini.bak"
            mv "$GAME/stwpatch.ini.new" "$GAME/stwpatch.ini"
            echo "  stwpatch.ini updated: new options added, your values kept (previous file: stwpatch.ini.bak)"
        fi
    else
        cp "$HERE/patch/stwpatch.ini" "$GAME/stwpatch.ini"
    fi
    echo "installed. config: $GAME/stwpatch.ini   logs: stwpatch.log (game), stwpatch_server.log (server)"
    echo "note: a Steam 'verify files' may remove opengl32.dll; just reinstall."
    ;;
uninstall)
    running && { echo "close the game / server first"; exit 1; }
    openal_cleanup
    steam_api_cleanup
    [ -f "$GAME/opengl32.dll" ] && rm -f "$GAME/opengl32.dll" && echo "  opengl32.dll removed"
    wine_override ""
    ;;
status)
    [ -f "$GAME/opengl32.dll" ] && echo "patched (opengl32.dll: game and dedicated server)" || echo "not patched"
    [ -f "$GAME/OpenAL64_orig.dll" ] && echo "WARNING: old OpenAL64 proxy present, run install again to clean it"
    [ -f "$GAME/steam_api64_orig.dll" ] && echo "WARNING: steam_api64_orig.dll present, run install again to clean it"
    [ -f "$GAME/stwpatch.log" ] && { echo "--- last log:"; tail -20 "$GAME/stwpatch.log"; }
    ;;
*)
    echo "usage: $0 install | uninstall | status"; exit 1 ;;
esac
