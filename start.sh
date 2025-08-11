#!/bin/bash

server_mount=/mnt/theisle-legacy/server

term_handler() {
    echo "Shutting down Server..."

    PID=$(pgrep -f "^${server_mount}/TheIsleServer.exe")
    if [[ -z $PID ]]; then
        echo "Could not find server instance. Assuming server is dead."
    else
        kill -n 15 "$PID"
    fi
    wineserver -k
    sleep 1
    echo "Shutdown complete"
    exit
}

trap 'term_handler' SIGTERM

mkdir -p /home/steam/.steam 2>/dev/null
chown -R steam:steam /home/steam 2>/dev/null

# Update game
if [ "${CHECK_UPDATES:-true}" == "true" ]; then
    echo "Checking for game updates..."
    /usr/bin/steamcmd +@sSteamCmdForcePlatformType windows +force_install_dir "$server_mount" +login anonymous +app_update 412680 validate +quit
    echo "Updating complete."
fi

# Configuration

# Cleanup Logs
LOG_DAYS=${LOG_DAYS:-30}
echo "Cleaning up logs older than $LOG_DAYS days..."
logs_path="$server_mount/TheIsle/Saved/Logs"
find "$logs_path" -name "*.log" -type f -mtime +$LOG_DAYS -exec rm {} \;

# Create MOTD
motd_path="$server_mount/TheIsle/Saved/MOTD.txt"
echo "Creating MOTD.txt..."
mkdir -p "$(dirname "$motd_path")"
echo "${ISLE_MOTD:-}" > "$motd_path"

# Generate Game.ini
config_path="$server_mount/TheIsle/Saved/Config/WindowsServer/Game.ini"

generate_game_ini() {
# TheIsle.IGameSession
    mkdir -p "$(dirname "$config_path")"
    cat > "$config_path" <<EOF
[/Script/TheIsle.IGameSession]
ServerName=${ISLE_SERVER_NAME:-Server}
ServerSteamGroup=${ISLE_SERVER_STEAM_GROUP:-}
bServerPrivate=${ISLE_PRIVATE:-false}
bServerDatabase=${ISLE_DATABASE:-true}
bFamilySharing=${ISLE_FAMILY_SHARING:-false}
ServerTag=${ISLE_SERVER_TAG:-0}
bServerGlobalChat=${ISLE_GLOBAL_CHAT:-true}
bServerNameTags=${ISLE_NAME_TAGS:-false}
bServerExperimental=${ISLE_EXPERIMENTAL:-false}
bServerBattleye=${ISLE_BATTLEYE:-true}
bServerAI=${ISLE_SERVER_AI:-true}
ServerAIMax=${ISLE_AI_MAX:-100}
ServerAIRate=${ISLE_AI_RATE:-1.0}
bServerAllPlayerSpawns=${ISLE_ALL_PLAYER_SPAWNS:-false}
bServerGrowth=${ISLE_GROWTH:-true}
bServerNesting=${ISLE_NESTING:-true}
bServerScent=${ISLE_SCENT:-true}
bServerAllowTurnInPlace=${ISLE_TURN_IN_PLACE:-false}
bServerFallDamage=${ISLE_FALL_DAMAGE:-true}
bServerAllowReplayRecording=${ISLE_REPLAY_RECORDING:-true}
ServerDeadBodyTime=${ISLE_DEAD_BODY_TIME:-10}
ServerRespawnTime=${ISLE_RESPAWN_TIME:-45}
ServerLogoutTime=${ISLE_LOGOUT_TIME:-60}
ServerFootprintLifetime=${ISLE_FOOTPRINT_LIFETIME:-60}
ServerDiscord=${ISLE_DISCORD_LINK:-}
bServerDynamicTimeOfDay=${ISLE_DYNAMIC_TOD:-true}
ServerTimeOfDayInSeconds=${ISLE_TOD:-21600}
ServerLengthOfDayInSeconds=${ISLE_DAY_LENGTH:-3600}
bServerDynamicWeather=${ISLE_DYNAMIC_WEATHER:-true}

EOF

    # Append multiple ServerAdmins entries
    if [ -n "$ISLE_SERVER_ADMINS" ]; then
        IFS=',' read -ra ADMIN_IDS <<< "$ISLE_SERVER_ADMINS"
        for id in "${ADMIN_IDS[@]}"; do
            echo "ServerAdmins=$id" >> "$config_path"
        done
    fi

    # Append multiple BannedUsers entries
    if [ -n "$ISLE_BANNED_USERS" ]; then
        IFS=',' read -ra BANNED_IDS <<< "$ISLE_BANNED_USERS"
        for id in "${BANNED_IDS[@]}"; do
            echo "BannedUsers=$id" >> "$config_path"
        done
    fi

    # TheIsle.IGameMode
    echo "
[/Script/TheIsle.IGameMode]
" >> "$config_path"

    # ProgressionOverrides (comma-separated: TRex=20,Carnotaurus=10)
    if [ -n "$ISLE_PROG_OVERRIDES" ]; then
        IFS=',' read -ra PROGRESSIONS <<< "$ISLE_PROG_OVERRIDES"
        for prog in "${PROGRESSIONS[@]}"; do
            key="\${prog%%=*}"
            val="\${prog##*=}"
            echo "ProgressionOverrides=(Row=\"$key\",Points=$val)" >> "$config_path"
        done
    fi

    # DisabledDinosaurs (comma-separated: TRex=20,Carnotaurus=10)
    if [ -n "$ISLE_DISABLED_DINOS" ]; then
        IFS=',' read -ra DINO_IDS <<< "$ISLE_DISABLED_DINOS"
        for id in "${DINO_IDS[@]}"; do
            echo "DisabledDinosaurs=$id" >> "$config_path"
        done
    fi

    echo "
[/Script/Engine.GameSession]
MaxSpectators=${ISLE_MAX_SPECTATORS:-0}
MaxPlayers=${ISLE_MAX_PLAYERS:-50}
" >> "$config_path"
}

echo "Generating Game.ini..."
generate_game_ini

# Generate Engine.ini
engine_path="$server_mount/TheIsle/Saved/Config/WindowsServer/Engine.ini"
generate_engine_ini() {
    mkdir -p "$(dirname "$engine_path")"
    cat > "$engine_path" <<EOF
[Core.Log]
LogPhysics=${LOG_PHYSICS:-NoLogging}
LogPakFile=${LOG_PAK:-NoLogging}
LogStreaming=${LOG_STREAM:-NoLogging}
LogSlateStyle=${LOG_SLATE:-NoLogging}
LogNet=${LOG_NET:-Verbose}
LogGameMode=${LOG_GAMEMODE:-Verbose}
LogConfig=${LOG_CONFIG:-Warning}
LogIDatabase=${LOG_DATABASE:-Verbose}
LogIsle=${LOG_ISLE:-Warning}

EOF
}

echo "Generating Engine.ini..."
generate_engine_ini

# Map path resolver
case "$ISLE_MAP_NAME" in
    "Thenyaw") MAP_PATH="/Game/TheIsle/Maps/Thenyaw_Island/Thenyaw_Island" ;;
    "Isle_V3") MAP_PATH="/Game/TheIsle/Maps/Landscape3/Isle_V3" ;;
    *) MAP_PATH="/Game/TheIsle/Maps/Thenyaw_Island/Thenyaw_Island" ;;
esac

# Start Xvfb
echo "Starting Xvfb..."
rm /tmp/.X0-lock 2>&1
Xvfb :0 -screen 0 1024x768x16 &

# Start server
echo "Starting server on map $ISLE_MAP_NAME..."
serve() {
    DISPLAY=:0.0 wine64 $server_mount/TheIsleServer.exe $MAP_PATH?Port=${ISLE_PORT:-7777}?QueryPort=${ISLE_QUERY_PORT:-27015} -log 2>&1 &
}
serve
ServerPID=$!
echo "Server started with PID $ServerPID"

wait $ServerPID