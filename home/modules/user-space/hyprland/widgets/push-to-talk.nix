{ config, pkgs, lib, ... }:

with lib;

let
  cfg = config.patrick.home.hyprland;
  keyPath = config.sops.secrets."hermes-agent/api-server-key".path;

  whisperModel = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin";
    hash = "sha256-oDd5yG3zMjB19eeWyyzlAp8A7Ihp7uP9+4l6/jbG0AI=";
  };

  piperVoiceOnnx = pkgs.fetchurl {
    url = "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/en_US-lessac-medium.onnx";
    hash = "sha256-Xv4J5pkCGHgnr2RuGm6dJp3udp+Yd9F7FrG0buqvAZ8=";
  };

  piperVoiceJson = pkgs.fetchurl {
    url = "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/en_US-lessac-medium.onnx.json";
    hash = "sha256-7+GcQXvtBV8taZCCSMa6ZQ+hNbyGiw5quz2hgdq2kKA=";
  };

  stateDir = "\${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hermes-ptt";

  hermes-ptt-start = pkgs.writeShellApplication {
    name = "hermes-ptt-start";
    runtimeInputs = with pkgs; [ pipewire coreutils ];
    text = ''
      pidfile="${stateDir}/pw-record.pid"
      wav="${stateDir}/recording.wav"
      startfile="${stateDir}/start.timestamp"
      mkdir -p "${stateDir}"

      if [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; then exit 0; fi

      rm -f "$wav" "$startfile"
      date +%s%N > "$startfile"
      pw-record "$wav" & echo $! > "$pidfile"
    '';
  };

  hermes-ptt-stop = pkgs.writeShellApplication {
    name = "hermes-ptt-stop";
    runtimeInputs = with pkgs; [
      whisper-cpp
      pipewire
      piper-tts
      curl
      jq
      libnotify
      coreutils
      gnused
    ];
    text = ''
      pidfile="${stateDir}/pw-record.pid"
      wav="${stateDir}/recording.wav"
      startfile="${stateDir}/start.timestamp"

      if [ ! -f "$pidfile" ]; then notify-send "Hermes voice" "No recording"; exit 0; fi
      pid=$(cat "$pidfile")
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      rm -f "$pidfile"

      if [ ! -f "$startfile" ]; then exit 0; fi
      start=$(cat "$startfile")
      end=$(date +%s%N)
      rm -f "$startfile"
      if [ $((end - start)) -lt 400000000 ]; then rm -f "$wav"; exit 0; fi

      if [ ! -s "$wav" ]; then notify-send "Hermes voice" "Recording empty"; rm -f "$wav"; exit 0; fi

      transcript=$(whisper-cli -m ${whisperModel} -f "$wav" --language en --no-timestamps --no-prints 2>/dev/null | tr -d '\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      rm -f "$wav"
      [ -n "$transcript" ] || { notify-send "Hermes voice" "Nothing heard"; exit 0; }

      key=$(cat ${keyPath})
      payload=$(jq -n --arg t "$transcript" '{"model":"hermes-agent","messages":[{"role":"user","content":$t}]}')

      resp=$(mktemp)
      if ! code=$(curl -s -o "$resp" -w "%{http_code}" \
        -H "Authorization: Bearer $key" \
        -H "Content-Type: application/json" \
        -d "$payload" \
        "http://badgey:8642/p/voice/v1/chat/completions"); then
        notify-send "Hermes voice" "API unreachable"
        rm -f "$resp"
        exit 0
      fi

      if [ "$code" != "200" ]; then
        body=$(cat "$resp")
        notify-send "Hermes voice" "API error $code: $body"
        rm -f "$resp"
        exit 0
      fi

      reply=$(jq -r '.choices[0].message.content' < "$resp")
      rm -f "$resp"
      if [ -z "$reply" ] || [ "$reply" = "null" ]; then notify-send "Hermes voice" "Empty reply"; exit 0; fi

      cleaned=$(printf '%s' "$reply" | sed -E \
        -e 's/\*\*([^*]+)\*\*/\1/g' \
        -e 's/\*([^*]+)\*/\1/g' \
        -e 's/\x60([^\x60]+)\x60/\1/g' \
        -e 's/\[([^]]+)\]\([^)]+\)/\1/g')

      reply_wav=$(mktemp --suffix=.wav)
      if ! printf '%s' "$cleaned" | piper --model ${piperVoiceOnnx} --config ${piperVoiceJson} --output-file "$reply_wav" 2>/dev/null; then
        notify-send "Hermes voice" "TTS failed"
        rm -f "$reply_wav"
        exit 0
      fi
      pw-play "$reply_wav"
      rm -f "$reply_wav"
    '';
  };
in
{
  config = mkIf (cfg.enable && cfg.shell == "native") {
    sops.secrets."hermes-agent/api-server-key" = { };
    home.packages = [ hermes-ptt-start hermes-ptt-stop ];
  };
}
