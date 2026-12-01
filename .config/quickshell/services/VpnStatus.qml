import QtQuick
import Quickshell.Io

Item {
    id: service

    width: 0
    height: 0

    property bool enabled: true
    property bool panelOpen: false
    property bool available: false
    property bool connected: false
    property bool reachable: false
    property bool checking: false
    property string connectionName: ""
    property string connectionType: ""
    property string device: ""
    property string ipAddress: ""
    property real latencyMs: -1

    readonly property string statusText: {
        if (!available) return "Unavailable"
        if (!connected) return "Disconnected"
        if (checking) return "Checking…"
        if (reachable) return "Connected"
        return "Unreachable"
    }

    function latencyText() {
        if (!connected) return "—"
        if (checking && latencyMs < 0) return "Checking…"
        if (!reachable || latencyMs < 0) return "Timeout"
        return (latencyMs < 10 ? latencyMs.toFixed(1) : latencyMs.toFixed(0)) + " ms"
    }

    function refresh() {
        if (!enabled || statusProcess.running) return
        checking = true
        statusProcess.running = true
    }

    function clearConnection(profileAvailable) {
        available = profileAvailable === true
        connected = false
        reachable = false
        connectionName = ""
        connectionType = ""
        device = ""
        ipAddress = ""
        latencyMs = -1
    }

    Process {
        id: statusProcess
        command: ["bash", "-c",
            "HAS_PROFILE=0; " +
            "nmcli -t -f TYPE connection show 2>/dev/null | " +
            "  awk '$0 ~ /^(vpn|wireguard|tun)$/ {found=1; exit} END {exit !found}' && HAS_PROFILE=1; " +
            "DETAILS=$(nmcli -t --escape no -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS device show tun0 2>/dev/null); " +
            "DEVICE=$(printf '%s\\n' \"$DETAILS\" | awk -F: '$1==\"GENERAL.DEVICE\" {print $2; exit}'); " +
            "TYPE=$(printf '%s\\n' \"$DETAILS\" | awk -F: '$1==\"GENERAL.TYPE\" {print $2; exit}'); " +
            "STATE=$(printf '%s\\n' \"$DETAILS\" | awk -F: '$1==\"GENERAL.STATE\" {sub(/^[^:]*:/, \"\"); print; exit}'); " +
            "PROFILE=$(printf '%s\\n' \"$DETAILS\" | awk -F: '$1==\"GENERAL.CONNECTION\" {sub(/^[^:]*:/, \"\"); print; exit}'); " +
            "ADDRESS=$(printf '%s\\n' \"$DETAILS\" | awk -F: '$1==\"IP4.ADDRESS[1]\" {sub(/^[^:]*:/, \"\"); sub(/\\/[0-9]+$/, \"\"); print; exit}'); " +
            "if [ \"$DEVICE\" != tun0 ] || [ \"$TYPE\" != tun ] || [[ \"$STATE\" != *connected* ]]; then " +
            "  printf 'VPN\\t%s\\tdisconnected\\n' \"$HAS_PROFILE\"; exit; " +
            "fi; " +
            "ACTIVE=external:$TYPE:$DEVICE:$PROFILE; " +
            "if [ -z \"$ACTIVE\" ]; then printf 'VPN\\t%s\\tdisconnected\\n' \"$HAS_PROFILE\"; exit; fi; " +
            "IFS=: read -r UUID TYPE DEVICE NAME <<< \"$ACTIVE\"; " +
            "if [ \"$UUID\" != external ] || [ ! -d \"/sys/class/net/$DEVICE\" ]; then " +
            "  printf 'VPN\\t%s\\tdisconnected\\n' \"$HAS_PROFILE\"; exit; " +
            "fi; " +
            "[ -n \"$NAME\" ] || NAME=$TYPE; " +
            "PING_TARGET=$(ip -4 route show dev \"$DEVICE\" 2>/dev/null | awk '$2==\"via\" {print $3; exit}'); " +
            "[ -n \"$PING_TARGET\" ] || PING_TARGET=1.1.1.1; " +
            "PING=failed; LATENCY=; " +
            "OUT=$(LC_ALL=C ping -n -I \"$DEVICE\" -c 1 -W 1 \"$PING_TARGET\" 2>/dev/null); RC=$?; " +
            "if [ \"$RC\" -eq 0 ]; then " +
            "  LATENCY=$(printf '%s\\n' \"$OUT\" | awk -F'time=' 'NF>1 {split($2,a,\" \"); gsub(/[<>=]/,\"\",a[1]); print a[1]; exit}'); " +
            "  PING=ok; " +
            "fi; " +
            "printf 'VPN\\t1\\tconnected\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' " +
            "  \"$PING\" \"$LATENCY\" \"$UUID\" \"$TYPE\" \"$DEVICE\" \"$NAME\" \"$ADDRESS\""
        ]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.split("\n")
                var snapshot = ""
                for (var i = lines.length - 1; i >= 0; i--) {
                    var line = lines[i].replace(/\r$/, "")
                    if (line.indexOf("VPN\t") === 0) {
                        snapshot = line
                        break
                    }
                }

                service.checking = false
                if (snapshot === "") {
                    service.clearConnection(false)
                    return
                }

                var fields = snapshot.split("\t")
                var state = fields.length >= 3 ? fields[2] : ""
                var profileAvailable = fields[1] === "1"
                if (state === "disconnected") {
                    service.clearConnection(profileAvailable)
                    return
                }
                if (state !== "connected" || fields.length < 10
                        || fields[5] === "" || fields[6] === "" || fields[7] === "") {
                    service.clearConnection(profileAvailable)
                    return
                }

                service.available = true
                service.connected = true
                service.reachable = fields[3] === "ok"
                service.latencyMs = fields[4] !== "" ? (parseFloat(fields[4]) || 0) : -1
                service.connectionType = fields[6]
                service.device = fields[7]
                service.connectionName = fields[8].trim()
                service.ipAddress = fields[9].trim()
            }
        }
        onExited: function(exitCode, exitStatus) {
            service.checking = false
            if (exitCode !== 0)
                service.clearConnection(false)
        }
    }

    Timer {
        interval: 1000
        running: service.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: service.refresh()
    }

    onPanelOpenChanged: if (panelOpen) refresh()

    onEnabledChanged: {
        if (!enabled) {
            clearConnection(false)
            checking = false
        } else {
            refresh()
        }
    }
}
