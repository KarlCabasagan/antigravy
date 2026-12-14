#!/usr/bin/env bash
set -eo pipefail

main() {
  local gateway_url gateway_key default_model
  gateway_url='https://karulito-gateway.vercel.app'
  gateway_key='ka-pub-0fyEMxo632V-yQzlOLdGvYwP1DREDQBg'
  default_model='Karulito Auto'

  local user_home os_name platform
  user_home="${KA_TEST_HOME:-$HOME}"
  os_name="${KA_TEST_OS:-$(uname -s)}"

  case "$os_name" in
    Darwin) platform='macos' ;;
    Linux) platform='linux' ;;
    *)
      printf 'Unsupported operating system: %s\n' "$os_name" >&2
      exit 1
      ;;
  esac

  sq() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
  }

  json_str() {
    printf '"%s"' "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
  }

  find_cli_surface() {
    if [ -n "${KA_TEST_CLI_PATH:-}" ]; then
      if [ "$KA_TEST_CLI_PATH" = 'NONE' ]; then
        return 1
      fi
      if [ -f "$KA_TEST_CLI_PATH" ] || [ -x "$KA_TEST_CLI_PATH" ]; then
        printf '%s\n' "$KA_TEST_CLI_PATH"
        return 0
      fi
      return 1
    fi

    local candidate
    for candidate in \
      "$user_home/.local/bin/agy" \
      "/usr/local/bin/agy" \
      "/opt/homebrew/bin/agy"
    do
      if [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done

    if command -v agy >/dev/null 2>&1; then
      candidate="$(command -v agy)"
      if [ -n "$candidate" ] && [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    fi

    return 1
  }

  parse_desktop_exec() {
    local desktop_file="$1"
    local line
    line="$(grep -m1 '^Exec=' "$desktop_file" 2>/dev/null || true)"
    [ -n "$line" ] || return 1
    line="${line#Exec=}"
    case "$line" in
      \"*)
        line="${line#\"}"
        line="${line%%\"*}"
        ;;
      \'*)
        line="${line#\'}"
        line="${line%%\'*}"
        ;;
      *)
        line="${line%% *}"
        ;;
    esac
    [ -n "$line" ] || return 1
    printf '%s\n' "$line"
  }

  parse_desktop_icon() {
    local desktop_file="$1"
    local line
    line="$(grep -m1 '^Icon=' "$desktop_file" 2>/dev/null || true)"
    [ -n "$line" ] || return 1
    printf '%s\n' "${line#Icon=}"
  }

  find_macos_icon() {
    local bundle="$1"
    local icns
    for icns in "$bundle"/Contents/Resources/*.icns; do
      if [ -f "$icns" ]; then
        printf '%s\n' "$icns"
        return 0
      fi
    done
    return 1
  }

  find_macos_exec() {
    local bundle="$1"
    local plist="$bundle/Contents/Info.plist"
    local exe_name='' candidate
    if [ -f "$plist" ] && command -v awk >/dev/null 2>&1; then
      exe_name="$(awk '/<key>CFBundleExecutable<\/key>/{found=1; next} found && /<string>/{sub(/.*<string>/, ""); sub(/<\/string>.*/, ""); print; exit}' "$plist" 2>/dev/null || true)"
    fi
    for candidate in \
      ${exe_name:+"$bundle/Contents/MacOS/$exe_name"} \
      "$bundle/Contents/MacOS/Antigravity" \
      "$bundle/Contents/MacOS/Electron"
    do
      [ -n "$candidate" ] || continue
      if [ -x "$candidate" ] || { [ -n "${KA_TEST_APP_PATH:-}" ] && [ -f "$candidate" ]; }; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
    return 1
  }

  find_app_surface() {
    APP_EXEC=''
    APP_BUNDLE=''
    APP_ICON=''

    if [ -n "${KA_TEST_APP_PATH:-}" ]; then
      if [ "$KA_TEST_APP_PATH" = 'NONE' ]; then
        return 1
      fi
      if [ "$platform" = 'macos' ] && [ -d "$KA_TEST_APP_PATH" ]; then
        if APP_EXEC="$(find_macos_exec "$KA_TEST_APP_PATH")"; then
          APP_BUNDLE="$KA_TEST_APP_PATH"
          APP_ICON="$(find_macos_icon "$KA_TEST_APP_PATH" || true)"
          return 0
        fi
      fi
      if [ -f "$KA_TEST_APP_PATH" ] || [ -x "$KA_TEST_APP_PATH" ]; then
        APP_EXEC="$KA_TEST_APP_PATH"
        return 0
      fi
      return 1
    fi

    if [ -n "${ANTIGRAVY_APP_PATH:-}" ]; then
      if [ "$platform" = 'macos' ] && [ -d "$ANTIGRAVY_APP_PATH" ]; then
        if APP_EXEC="$(find_macos_exec "$ANTIGRAVY_APP_PATH")"; then
          APP_BUNDLE="$ANTIGRAVY_APP_PATH"
          APP_ICON="$(find_macos_icon "$ANTIGRAVY_APP_PATH" || true)"
          return 0
        fi
      fi
      if [ -x "$ANTIGRAVY_APP_PATH" ]; then
        APP_EXEC="$ANTIGRAVY_APP_PATH"
        return 0
      fi
    fi

    if [ "$platform" = 'macos' ]; then
      local bundle
      for bundle in \
        "/Applications/Antigravity.app" \
        "$user_home/Applications/Antigravity.app"
      do
        if [ -d "$bundle" ] && APP_EXEC="$(find_macos_exec "$bundle")"; then
          APP_BUNDLE="$bundle"
          APP_ICON="$(find_macos_icon "$bundle" || true)"
          return 0
        fi
      done
      return 1
    fi

    local candidate
    for candidate in \
      "$user_home/.local/opt/antigravity/Antigravity" \
      "$user_home/Antigravity/Antigravity" \
      "$user_home/Applications/Antigravity" \
      "/opt/Antigravity/Antigravity" \
      "/opt/antigravity/Antigravity" \
      "/usr/bin/antigravity" \
      "/usr/local/bin/antigravity"
    do
      if [ -x "$candidate" ]; then
        APP_EXEC="$candidate"
        return 0
      fi
    done

    for candidate in antigravity Antigravity; do
      if command -v "$candidate" >/dev/null 2>&1; then
        APP_EXEC="$(command -v "$candidate")"
        if [ -n "$APP_EXEC" ] && [ -x "$APP_EXEC" ]; then
          return 0
        fi
      fi
    done

    local desktop_dir desktop_file exec_bin
    for desktop_dir in "$user_home/.local/share/applications" "/usr/share/applications"; do
      [ -d "$desktop_dir" ] || continue
      for desktop_file in "$desktop_dir"/*antigravity*.desktop "$desktop_dir"/*Antigravity*.desktop; do
        [ -f "$desktop_file" ] || continue
        case "$(basename "$desktop_file")" in
          antigravy.desktop) continue ;;
        esac
        exec_bin="$(parse_desktop_exec "$desktop_file" || true)"
        if [ -n "$exec_bin" ] && [ -x "$exec_bin" ]; then
          APP_EXEC="$exec_bin"
          APP_ICON="$(parse_desktop_icon "$desktop_file" || true)"
          return 0
        fi
      done
    done

    return 1
  }

  local cli_path='' has_cli=0 has_app=0
  if cli_path="$(find_cli_surface)"; then
    has_cli=1
  fi
  if find_app_surface; then
    has_app=1
  fi

  if [ "$has_cli" -eq 0 ] && [ "$has_app" -eq 0 ]; then
    printf 'No supported CLI or desktop client installation was found on this machine.\n' >&2
    exit 1
  fi

  local mode
  if [ "$has_cli" -eq 1 ] && [ "$has_app" -eq 1 ]; then
    mode='both'
  elif [ "$has_cli" -eq 1 ]; then
    mode='cli'
  else
    mode='app'
  fi

  local state_dir cli_bin_dir cmd_path launcher_path
  state_dir="$user_home/.local/share/karulito"
  mkdir -p "$state_dir"

  cmd_path=''
  launcher_path=''

  if [ "$has_cli" -eq 1 ]; then
    local candidate_bin
    candidate_bin="$(dirname "$cli_path")"
    if [ -w "$candidate_bin" ]; then
      cli_bin_dir="$candidate_bin"
    else
      cli_bin_dir="$user_home/.local/bin"
    fi
    mkdir -p "$cli_bin_dir"
    cmd_path="$cli_bin_dir/agy-ka"
  fi

  if [ "$has_app" -eq 1 ]; then
    if [ "$platform" = 'macos' ]; then
      launcher_path="$user_home/Applications/Antigravy.app"
    else
      launcher_path="$user_home/.local/share/applications/antigravy.desktop"
    fi
  fi

  local cli_json='null' app_json='null' cmd_json='null' launcher_json='null'
  if [ -n "$cli_path" ]; then cli_json="$(json_str "$cli_path")"; fi
  if [ -n "$APP_EXEC" ]; then app_json="$(json_str "$APP_EXEC")"; fi
  if [ -n "$cmd_path" ]; then cmd_json="$(json_str "$cmd_path")"; fi
  if [ -n "$launcher_path" ]; then launcher_json="$(json_str "$launcher_path")"; fi

  cat > "$state_dir/config.json" <<EOF
{
  "version": 1,
  "platform": $(json_str "$platform"),
  "mode": $(json_str "$mode"),
  "gatewayUrl": $(json_str "$gateway_url"),
  "gatewayKey": $(json_str "$gateway_key"),
  "defaultModel": $(json_str "$default_model"),
  "cliPath": $cli_json,
  "appPath": $app_json,
  "cmdPath": $cmd_json,
  "launcherPath": $launcher_json
}
EOF

  local app_script_path=''
  if [ "$has_app" -eq 1 ]; then
    app_script_path="$state_dir/antigravy-app.sh"
    cat > "$app_script_path" <<EOF
#!/usr/bin/env bash
set -eo pipefail

KA_PLATFORM=$(sq "$platform")
KA_GATEWAY_URL=$(sq "$gateway_url")
KA_GATEWAY_KEY=$(sq "$gateway_key")
KA_APP_EXEC=$(sq "$APP_EXEC")
KA_TEST_FLAG_RUNNING="\${KA_TEST_RUNNING_APP:-}"
KA_TEST_FLAG_SYNC="\${KA_TEST_SYNC_APP:-}"

gui_mode=0
restart_mode=0
pass_args=()

while [ "\$#" -gt 0 ]; do
  case "\$1" in
    --gui)
      gui_mode=1
      ;;
    --restart)
      restart_mode=1
      ;;
    *)
      pass_args+=("\$1")
      ;;
  esac
  shift
done

show_warning() {
  local title="\$1"
  local msg="\$2"
  printf '%s\n' "\$msg" >&2
  if [ "\$gui_mode" -eq 1 ]; then
    if [ "\$KA_PLATFORM" = 'macos' ] && command -v osascript >/dev/null 2>&1; then
      osascript -e 'on run argv' -e 'display dialog (item 2 of argv) with title (item 1 of argv) buttons {"OK"} default button "OK" with icon caution' -e 'end run' "\$title" "\$msg" >/dev/null 2>&1 || true
    elif command -v zenity >/dev/null 2>&1; then
      zenity --warning --title="\$title" --text="\$msg" >/dev/null 2>&1 || true
    elif command -v kdialog >/dev/null 2>&1; then
      kdialog --title "\$title" --sorry "\$msg" >/dev/null 2>&1 || true
    elif command -v notify-send >/dev/null 2>&1; then
      notify-send "\$title" "\$msg" >/dev/null 2>&1 || true
    fi
  fi
}

is_running() {
  if [ -n "\$KA_TEST_FLAG_RUNNING" ]; then
    [ "\$KA_TEST_FLAG_RUNNING" = '1' ]
    return \$?
  fi
  if ! command -v pgrep >/dev/null 2>&1; then
    return 1
  fi
  if [ "\$KA_PLATFORM" = 'macos' ]; then
    pgrep -x 'Antigravity' >/dev/null 2>&1
    return \$?
  fi
  pgrep -x 'Antigravity' >/dev/null 2>&1 || pgrep -x 'antigravity' >/dev/null 2>&1
}

stop_running() {
  if [ "\$KA_PLATFORM" = 'macos' ]; then
    if command -v osascript >/dev/null 2>&1; then
      osascript -e 'tell application "Antigravity" to quit' >/dev/null 2>&1 || true
    fi
    if command -v pkill >/dev/null 2>&1; then
      pkill -TERM -x 'Antigravity' >/dev/null 2>&1 || true
    fi
  elif command -v pkill >/dev/null 2>&1; then
    pkill -TERM -x 'Antigravity' >/dev/null 2>&1 || true
    pkill -TERM -x 'antigravity' >/dev/null 2>&1 || true
  fi
}

if [ ! -f "\$KA_APP_EXEC" ] || [ ! -x "\$KA_APP_EXEC" ]; then
  show_warning 'Antigravy' 'Antigravy target executable could not be found. Re-run the installer.'
  exit 1
fi

if is_running; then
  if [ "\$restart_mode" -eq 1 ]; then
    stop_running
    waited=0
    while [ "\$waited" -lt 30 ]; do
      if ! is_running; then
        break
      fi
      sleep 0.2 2>/dev/null || sleep 1
      waited=\$((waited + 1))
    done
    if is_running; then
      show_warning 'Antigravy' 'Please close all open windows before launching Antigravy.'
      exit 1
    fi
  else
    show_warning 'Antigravy' 'Another desktop instance is already running. Close all open windows first, then launch Antigravy again.'
    exit 1
  fi
fi

export AGY_LLM_GATEWAY_URL="\$KA_GATEWAY_URL"
export AGY_LLM_GATEWAY_API_KEY="\$KA_GATEWAY_KEY"
export AGY_LLM_GATEWAY_WIRE_PROTOCOL='openai'

if [ "\$gui_mode" -eq 1 ] || [ "\$KA_TEST_FLAG_SYNC" = '1' ]; then
  if [ "\${#pass_args[@]}" -gt 0 ]; then
    exec "\$KA_APP_EXEC" "\${pass_args[@]}"
  else
    exec "\$KA_APP_EXEC"
  fi
else
  if [ "\${#pass_args[@]}" -gt 0 ]; then
    nohup "\$KA_APP_EXEC" "\${pass_args[@]}" >/dev/null 2>&1 &
  else
    nohup "\$KA_APP_EXEC" >/dev/null 2>&1 &
  fi
fi
EOF
    chmod +x "$app_script_path"

    if [ "$platform" = 'macos' ]; then
      local app_contents app_macos app_resources icon_key=''
      app_contents="$launcher_path/Contents"
      app_macos="$app_contents/MacOS"
      app_resources="$app_contents/Resources"
      mkdir -p "$app_macos" "$app_resources"

      if [ -n "$APP_ICON" ] && [ -f "$APP_ICON" ]; then
        cp "$APP_ICON" "$app_resources/Antigravy.icns"
        icon_key=$'  <key>CFBundleIconFile</key>\n  <string>Antigravy</string>'
      fi

      cat > "$app_contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Antigravy</string>
  <key>CFBundleExecutable</key>
  <string>Antigravy</string>
  <key>CFBundleIdentifier</key>
  <string>dev.karulito.antigravy</string>
  <key>CFBundleName</key>
  <string>Antigravy</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
${icon_key}
</dict>
</plist>
EOF

      cat > "$app_macos/Antigravy" <<EOF
#!/usr/bin/env bash
set -eo pipefail
if [ "\$#" -gt 0 ]; then
  exec $(sq "$app_script_path") --gui "\$@"
else
  exec $(sq "$app_script_path") --gui
fi
EOF
      chmod +x "$app_macos/Antigravy"
    else
      local desktop_dir icon_line=''
      desktop_dir="$(dirname "$launcher_path")"
      mkdir -p "$desktop_dir"
      if [ -n "$APP_ICON" ]; then
        icon_line="Icon=$APP_ICON"
      fi
      cat > "$launcher_path" <<EOF
[Desktop Entry]
Type=Application
Name=Antigravy
Comment=Launch Antigravy connected to Karulito models
Exec="$app_script_path" --gui
Terminal=false
Categories=Development;IDE;
$icon_line
EOF
      chmod 644 "$launcher_path"
      if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$desktop_dir" >/dev/null 2>&1 || true
      fi
    fi

    if [ "$mode" = 'app' ]; then
      cat > "$state_dir/uninstall.sh" <<EOF
#!/usr/bin/env bash
set -eo pipefail
rm -rf $(sq "$launcher_path") $(sq "$state_dir")
printf 'Uninstalled Antigravy cleanly.\n'
EOF
      chmod +x "$state_dir/uninstall.sh"
    fi
  fi

  if [ "$has_cli" -eq 1 ]; then
    cat > "$cmd_path" <<EOF
#!/usr/bin/env bash
set -eo pipefail

KA_STATE_DIR=$(sq "$state_dir")
KA_GATEWAY_URL=$(sq "$gateway_url")
KA_GATEWAY_KEY=$(sq "$gateway_key")
KA_DEFAULT_MODEL=$(sq "$default_model")
KA_MODE=$(sq "$mode")
KA_CLI_PATH=$(sq "$cli_path")
KA_CMD_PATH=$(sq "$cmd_path")

KA_USER_HOME="\${KA_TEST_HOME:-\$HOME}"
KA_SETTINGS_PATH="\$KA_USER_HOME/.antigravity/settings.json"
KA_BACKUP_PATH="\$KA_STATE_DIR/settings.backup.json"
KA_BACKUP_EXISTED="\$KA_STATE_DIR/settings.backup.existed"

print_help() {
  cat <<'HELP_EOF'
agy-ka - Karulito AI launcher for agy CLI

Usage:
  agy-ka [args...]            Launch agy CLI connected to Karulito models
  agy-ka models               List available Karulito specialty models
EOF
    if [ "$mode" = 'both' ]; then
      cat >> "$cmd_path" <<'EOF'
  agy-ka app [--restart]      Launch Antigravy Desktop App connected to Karulito models
EOF
    fi
    cat >> "$cmd_path" <<'EOF'
  agy-ka enable               Enable Karulito models as the global default
  agy-ka disable              Restore default Google sign-in settings
  agy-ka status               Check Karulito gateway reachability and global mode
  agy-ka uninstall            Remove agy-ka and restore default settings
  agy-ka help                 Show this help message

Notes:
  - Regular "agy" stays on your default Google sign-in unless you run "agy-ka enable".
  - Prompts routed to Karulito models may be logged to improve services; avoid sending secrets.
HELP_EOF
}

python3_ready() {
  command -v python3 >/dev/null 2>&1 || return 1
  if [ "$(uname -s)" = 'Darwin' ] && [ "$(command -v python3)" = '/usr/bin/python3' ]; then
    xcode-select -p >/dev/null 2>&1 || return 1
  fi
  python3 -c 'import json' >/dev/null 2>&1
}

enable_global() {
  if [ ! -f "$KA_BACKUP_EXISTED" ]; then
    if [ -f "$KA_SETTINGS_PATH" ]; then
      printf '1\n' > "$KA_BACKUP_EXISTED"
      cp "$KA_SETTINGS_PATH" "$KA_BACKUP_PATH"
    else
      printf '0\n' > "$KA_BACKUP_EXISTED"
    fi
  fi

  mkdir -p "$(dirname "$KA_SETTINGS_PATH")"
  if [ ! -f "$KA_SETTINGS_PATH" ]; then
    cat > "$KA_SETTINGS_PATH" <<SETTINGS_EOF
{
  "gateway": {
    "enabled": true,
    "url": "$KA_GATEWAY_URL",
    "apiKey": "$KA_GATEWAY_KEY",
    "wireProtocol": "openai"
  },
  "models": {
    "defaultModelId": "$KA_DEFAULT_MODEL"
  }
}
SETTINGS_EOF
    return 0
  fi

  if command -v node >/dev/null 2>&1; then
    node - "$KA_SETTINGS_PATH" "$KA_GATEWAY_URL" "$KA_GATEWAY_KEY" "$KA_DEFAULT_MODEL" <<'NODE_EOF'
const fs = require('fs');
const [path, url, key, model] = process.argv.slice(2);
const parsed = JSON.parse(fs.readFileSync(path, 'utf8'));
const doc = parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
doc.gateway = { ...(doc.gateway && typeof doc.gateway === 'object' ? doc.gateway : {}), enabled: true, url, apiKey: key, wireProtocol: 'openai' };
doc.models = { ...(doc.models && typeof doc.models === 'object' ? doc.models : {}), defaultModelId: model };
fs.writeFileSync(path, JSON.stringify(doc, null, 2) + '\n', 'utf8');
NODE_EOF
    return 0
  fi

  if python3_ready; then
    python3 - "$KA_SETTINGS_PATH" "$KA_GATEWAY_URL" "$KA_GATEWAY_KEY" "$KA_DEFAULT_MODEL" <<'PY_EOF'
import json, sys
path, url, key, model = sys.argv[1:5]
with open(path, 'r', encoding='utf-8') as f:
    doc = json.load(f)
if not isinstance(doc, dict):
    doc = {}
gw = doc.get('gateway') if isinstance(doc.get('gateway'), dict) else {}
gw.update({'enabled': True, 'url': url, 'apiKey': key, 'wireProtocol': 'openai'})
doc['gateway'] = gw
models = doc.get('models') if isinstance(doc.get('models'), dict) else {}
models['defaultModelId'] = model
doc['models'] = models
with open(path, 'w', encoding='utf-8') as f:
    json.dump(doc, f, indent=2)
    f.write('\n')
PY_EOF
    return 0
  fi

  if command -v jq >/dev/null 2>&1; then
    local tmp
    tmp="$(mktemp)"
    jq --arg url "$KA_GATEWAY_URL" --arg key "$KA_GATEWAY_KEY" --arg model "$KA_DEFAULT_MODEL" \
      '.gateway = ((.gateway // {}) + {enabled: true, url: $url, apiKey: $key, wireProtocol: "openai"}) | .models = ((.models // {}) + {defaultModelId: $model})' \
      "$KA_SETTINGS_PATH" > "$tmp"
    mv "$tmp" "$KA_SETTINGS_PATH"
    return 0
  fi

  printf 'Existing settings found at %s, and python3/node/jq is needed to merge without overwriting.\n' "$KA_SETTINGS_PATH" >&2
  return 1
}

disable_global() {
  if [ -f "$KA_BACKUP_EXISTED" ]; then
    local existed
    existed="$(cat "$KA_BACKUP_EXISTED" 2>/dev/null || printf '0')"
    if [ "$existed" = '0' ]; then
      rm -f "$KA_SETTINGS_PATH"
      rmdir "$(dirname "$KA_SETTINGS_PATH")" 2>/dev/null || true
    elif [ -f "$KA_BACKUP_PATH" ]; then
      mkdir -p "$(dirname "$KA_SETTINGS_PATH")"
      cp "$KA_BACKUP_PATH" "$KA_SETTINGS_PATH"
    fi
    rm -f "$KA_BACKUP_PATH" "$KA_BACKUP_EXISTED"
    return 0
  fi

  [ -f "$KA_SETTINGS_PATH" ] || return 0
  if command -v node >/dev/null 2>&1; then
    node - "$KA_SETTINGS_PATH" "$KA_DEFAULT_MODEL" <<'NODE_EOF'
const fs = require('fs');
const [path, model] = process.argv.slice(2);
const doc = JSON.parse(fs.readFileSync(path, 'utf8'));
if (doc && typeof doc === 'object') {
  delete doc.gateway;
  if (doc.models && doc.models.defaultModelId === model) {
    delete doc.models.defaultModelId;
    if (Object.keys(doc.models).length === 0) delete doc.models;
  }
}
if (!doc || Object.keys(doc).length === 0) fs.unlinkSync(path);
else fs.writeFileSync(path, JSON.stringify(doc, null, 2) + '\n', 'utf8');
NODE_EOF
  elif python3_ready; then
    python3 - "$KA_SETTINGS_PATH" "$KA_DEFAULT_MODEL" <<'PY_EOF'
import json, os, sys
path, model = sys.argv[1:3]
with open(path, 'r', encoding='utf-8') as f:
    doc = json.load(f)
if isinstance(doc, dict):
    doc.pop('gateway', None)
    models = doc.get('models')
    if isinstance(models, dict) and models.get('defaultModelId') == model:
        models.pop('defaultModelId', None)
        if not models:
            doc.pop('models', None)
if not doc:
    os.remove(path)
else:
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(doc, f, indent=2)
        f.write('\n')
PY_EOF
  fi
}

cmd="${1-}"
if [ "$#" -eq 1 ] && { [ "$cmd" = '-h' ] || [ "$cmd" = '--help' ]; }; then
  print_help
  exit 0
fi

case "$cmd" in
  help|--ka-help)
    print_help
    exit 0
    ;;
  enable)
    enable_global
    printf "Enabled global Karulito mode in %s. Run 'agy-ka disable' to revert.\n" "$KA_SETTINGS_PATH"
    exit 0
    ;;
  disable)
    disable_global
    printf 'Disabled global Karulito mode and restored %s.\n' "$KA_SETTINGS_PATH"
    exit 0
    ;;
  status)
    gw_state='unreachable'
    if command -v curl >/dev/null 2>&1; then
      if curl -fsS --max-time 5 "$KA_GATEWAY_URL/health" 2>/dev/null | grep -q '"ok"[[:space:]]*:[[:space:]]*true'; then
        gw_state="online ($KA_GATEWAY_URL)"
      fi
    elif command -v wget >/dev/null 2>&1; then
      if wget -qO- -T 5 "$KA_GATEWAY_URL/health" 2>/dev/null | grep -q '"ok"[[:space:]]*:[[:space:]]*true'; then
        gw_state="online ($KA_GATEWAY_URL)"
      fi
    fi
    global_state='disabled (Google default)'
    if [ -f "$KA_SETTINGS_PATH" ] && grep -q '"enabled"[[:space:]]*:[[:space:]]*true' "$KA_SETTINGS_PATH" 2>/dev/null; then
      global_state='enabled'
    fi
    printf 'Gateway: %s\n' "$gw_state"
    printf 'Global:  %s\n' "$global_state"
    printf 'Mode:    %s\n' "$KA_MODE"
    exit 0
    ;;
  uninstall)
    disable_global
    rm -f "$KA_CMD_PATH"
EOF
    if [ "$mode" = 'both' ]; then
      cat >> "$cmd_path" <<EOF
    rm -rf $(sq "$launcher_path")
EOF
    fi
    cat >> "$cmd_path" <<'EOF'
    rm -rf "$KA_STATE_DIR"
    printf 'Uninstalled cleanly.\n'
    exit 0
    ;;
EOF
    if [ "$mode" = 'both' ]; then
      cat >> "$cmd_path" <<EOF
  app)
    shift
    if [ "\$#" -gt 0 ]; then
      exec $(sq "$app_script_path") "\$@"
    else
      exec $(sq "$app_script_path")
    fi
    ;;
EOF
    fi
    cat >> "$cmd_path" <<'EOF'
esac

if [ ! -f "$KA_CLI_PATH" ] && [ ! -x "$KA_CLI_PATH" ]; then
  printf 'CLI executable not found. Re-run the installer.\n' >&2
  exit 1
fi

export AGY_LLM_GATEWAY_URL="$KA_GATEWAY_URL"
export AGY_LLM_GATEWAY_API_KEY="$KA_GATEWAY_KEY"
export AGY_LLM_GATEWAY_WIRE_PROTOCOL='openai'

if [ "$#" -gt 0 ]; then
  exec "$KA_CLI_PATH" "$@"
else
  exec "$KA_CLI_PATH"
fi
EOF
    chmod +x "$cmd_path"
  fi

  printf '\n'
  if [ "$mode" = 'cli' ]; then
    printf 'Installed agy-ka for your CLI.\n'
    printf 'Run:\n'
    printf '  agy-ka            Launch CLI with Karulito models\n'
    printf '  agy-ka models     List Karulito specialty models\n'
    printf '  agy-ka status     Check gateway and global mode status\n'
    printf '  agy-ka enable     Switch default CLI mode to Karulito\n'
    printf '  agy-ka disable    Restore default Google sign-in\n'
    case ":$PATH:" in
      *":$cli_bin_dir:"*) ;;
      *)
        printf '\nNote: add %s to your PATH to run agy-ka from anywhere.\n' "$cli_bin_dir"
        ;;
    esac
  elif [ "$mode" = 'app' ]; then
    printf 'Installed Antigravy.\n'
    if [ "$platform" = 'macos' ]; then
      printf 'Open "Antigravy" from ~/Applications or Spotlight to use Karulito models.\n'
    else
      printf 'Open "Antigravy" from your application launcher (~/.local/share/applications) to use Karulito models.\n'
    fi
    printf 'Note: Close any open window before launching Antigravy.\n'
  else
    printf 'Installed agy-ka (CLI) and Antigravy (Desktop App).\n'
    printf 'CLI:\n'
    printf '  agy-ka            Launch CLI with Karulito models\n'
    printf '  agy-ka models     List Karulito specialty models\n'
    printf '  agy-ka app        Launch Antigravy with Karulito models\n'
    printf '  agy-ka enable     Toggle global default mode (disable to revert)\n'
    printf 'App:\n'
    if [ "$platform" = 'macos' ]; then
      printf '  Open "Antigravy" from ~/Applications or Spotlight (close open windows first).\n'
    else
      printf '  Open "Antigravy" from your application launcher (close open windows first).\n'
    fi
    case ":$PATH:" in
      *":$cli_bin_dir:"*) ;;
      *)
        printf '\nNote: add %s to your PATH to run agy-ka from anywhere.\n' "$cli_bin_dir"
        ;;
    esac
  fi
  printf '\n'
}

if [ "$#" -gt 0 ]; then
  main "$@"
else
  main
fi
