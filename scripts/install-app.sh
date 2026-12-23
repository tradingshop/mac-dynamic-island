#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
source_app="$root/build/Mac Dynamic Island.app"
destination="/Applications/Mac Dynamic Island.app"
bundle_id="local.dken.MacDynamicIsland"

verify_app() {
    local app="$1"
    [[ -d "$app" && -x "$app/Contents/MacOS/MacDynamicIsland" ]] || {
        echo "Приложение не найдено или неполно: $app" >&2
        return 1
    }
    /usr/bin/plutil -lint "$app/Contents/Info.plist" >/dev/null
    [[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" == "$bundle_id" ]] || {
        echo "Неожиданный идентификатор приложения: $app" >&2
        return 1
    }
    /usr/bin/codesign --verify --deep --strict "$app"
}

verify_app "$source_app"
[[ -w /Applications ]] || {
    echo "Нет права записи в /Applications. Установи приложение из учётной записи с правом записи в эту папку." >&2
    exit 1
}

stage="$(/usr/bin/mktemp -d /Applications/.MacDynamicIsland.install.XXXXXX)"
staged_app="$stage/Mac Dynamic Island.app"
backup="$stage/previous.app"
installed=0

cleanup() {
    local result=$?
    trap - EXIT
    if [[ "$result" -ne 0 && -d "$backup" ]]; then
        if [[ "$installed" -eq 1 && -d "$destination" ]]; then
            /bin/mv "$destination" "$stage/failed.app"
        fi
        /bin/mv "$backup" "$destination" || {
            echo "Не удалось восстановить предыдущую версию. Она сохранена в $backup" >&2
            exit "$result"
        }
    fi
    if [[ "$stage" == /Applications/.MacDynamicIsland.install.* ]]; then
        /bin/rm -rf -- "$stage"
    fi
    exit "$result"
}
trap cleanup EXIT

/usr/bin/ditto "$source_app" "$staged_app"
verify_app "$staged_app"

# Quit only a running copy from the project or the installation destination.
for pid in $(/usr/bin/pgrep -x MacDynamicIsland || true); do
    executable="$(/bin/ps -p "$pid" -o comm= | /usr/bin/sed 's/^[[:space:]]*//')"
    if [[ "$executable" == "$source_app/Contents/MacOS/MacDynamicIsland" ||
          "$executable" == "$destination/Contents/MacOS/MacDynamicIsland" ]]; then
        /bin/kill -TERM "$pid"
        for _ in {1..50}; do
            /bin/kill -0 "$pid" 2>/dev/null || break
            /bin/sleep 0.1
        done
        if /bin/kill -0 "$pid" 2>/dev/null; then
            echo "Приложение не завершилось. Закрой его и повтори установку." >&2
            exit 1
        fi
    else
        echo "Запущена другая копия Mac Dynamic Island. Закрой её и повтори установку." >&2
        exit 1
    fi
done

if [[ -e "$destination" ]]; then
    verify_app "$destination"
    /bin/mv "$destination" "$backup"
fi
/bin/mv "$staged_app" "$destination"
installed=1
verify_app "$destination"
/usr/bin/open "$destination"
echo "Установлено и запущено: $destination"
