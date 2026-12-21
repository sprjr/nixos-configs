{
  config,
  pkgs,
  lib,
  ...
}:

let
  cfg = config.services.kokoro-tts;

  kokoroOnnx = pkgs.python3Packages.buildPythonPackage rec {
    pname = "kokoro-onnx";
    version = "0.4.7";
    pyproject = true;

    src = pkgs.fetchurl {
      url = "https://files.pythonhosted.org/packages/source/k/kokoro-onnx/kokoro_onnx-0.4.7.tar.gz";
      hash = "sha256-qEcK6do1OQvjmhZsSBolKjWX05LBiRP6DN1qZCAOLk4=";
    };

    build-system = [ pkgs.python3Packages.hatchling ];
    dependencies = with pkgs.python3Packages; [
      colorlog
      numpy
      onnxruntime
      phonemizer
    ];

    doCheck = false;

    postPatch = ''
      substituteInPlace pyproject.toml \
        --replace-fail '"espeakng-loader>=0.2.4",' "" \
        --replace-fail '"phonemizer-fork==3.3.1",' '"phonemizer>=3.3.0",'
      substituteInPlace src/kokoro_onnx/tokenizer.py \
        --replace-fail 'import espeakng_loader' 'import ctypes.util' \
        --replace-fail 'espeak_config.data_path = espeakng_loader.get_data_path()' 'espeak_config.data_path = os.getenv("ESPEAK_DATA_PATH")' \
        --replace-fail 'espeak_config.lib_path = espeakng_loader.get_library_path()' 'espeak_config.lib_path = os.getenv("ESPEAK_LIBRARY") or ctypes.util.find_library("espeak-ng")'
    '';

    meta = with lib; {
      description = "Text-to-speech with Kokoro and ONNX Runtime";
      homepage = "https://github.com/thewh1teagle/kokoro-onnx";
      license = licenses.mit;
    };
  };

  model = pkgs.fetchurl {
    url = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx";
    hash = "sha256-fV347PfUsYeAFaMmhgU/0O6+K8N3I0YIdkzA7zY2psU=";
  };

  voices = pkgs.fetchurl {
    url = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin";
    hash = "sha256-vKYQuDCOjZnzLm/kGX5+wBZ5Jk7+0MrJFA/pwp8fv30=";
  };

  pythonEnv = pkgs.python3.withPackages (_: [ kokoroOnnx ]);

  server = pkgs.writeText "kokoro-tts-server.py" ''
    #!/usr/bin/env python3
    import argparse
    import io
    import json
    import re
    import threading
    import wave
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    import numpy as np
    from kokoro_onnx import Kokoro
    from kokoro_onnx.config import EspeakConfig, MAX_PHONEME_LENGTH

    LOCK = threading.Lock()
    KOKORO = None
    PHONEME_LIMIT = MAX_PHONEME_LENGTH - 30


    def split_text(kokoro, text, lang):
        sentences = [s.strip() for s in re.split(r"(?<=[.!?])\s+|\n+", text.strip()) if s.strip()]
        if not sentences:
            return []
        chunks = []
        for sentence in sentences:
            chunks.extend(split_long(kokoro, sentence, lang))
        return chunks


    def split_long(kokoro, text, lang):
        if len(kokoro.tokenizer.phonemize(text, lang)) <= PHONEME_LIMIT:
            return [text]
        parts = [p.strip() for p in re.split(r"(?<=[,;:])\s+", text) if p.strip()]
        if len(parts) > 1:
            return pack(kokoro, parts, lang)
        words = text.split()
        if len(words) <= 1:
            return [text]
        result = []
        current = []
        for word in words:
            candidate = " ".join(current + [word])
            if current and len(kokoro.tokenizer.phonemize(candidate, lang)) > PHONEME_LIMIT:
                result.append(" ".join(current))
                current = [word]
            else:
                current.append(word)
        if current:
            result.append(" ".join(current))
        return result


    def pack(kokoro, parts, lang):
        result = []
        current = []
        for part in parts:
            candidate = " ".join(current + [part])
            if current and len(kokoro.tokenizer.phonemize(candidate, lang)) > PHONEME_LIMIT:
                result.extend(split_long(kokoro, " ".join(current), lang))
                current = [part]
            else:
                current.append(part)
        if current:
            result.extend(split_long(kokoro, " ".join(current), lang))
        return result


    def synthesize(text, voice, speed, lang):
        global KOKORO
        with LOCK:
            chunks = split_text(KOKORO, text, lang)
            if not chunks:
                raise ValueError("text is empty")
            sample_rate = None
            pieces = []
            for index, chunk in enumerate(chunks):
                audio, sample_rate = KOKORO.create(
                    chunk, voice=voice, speed=speed, lang=lang, trim=True
                )
                if index:
                    pieces.append(np.zeros(int(sample_rate * 0.08), dtype=np.float32))
                pieces.append(audio.astype(np.float32))
            merged = np.concatenate(pieces)
        pcm = (np.clip(merged, -1.0, 1.0) * 32767.0).astype("<i2")
        buf = io.BytesIO()
        with wave.open(buf, "wb") as wav:
            wav.setnchannels(1)
            wav.setsampwidth(2)
            wav.setframerate(sample_rate)
            wav.writeframes(pcm.tobytes())
        return buf.getvalue()


    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def _send(self, code, body, content_type):
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _json(self, code, payload):
            self._send(code, json.dumps(payload).encode("utf-8"), "application/json")

        def do_GET(self):
            if self.path == "/health":
                self._json(200, {"status": "ok"})
            else:
                self._json(404, {"error": "not found"})

        def do_POST(self):
            if self.path not in ("/tts", "/"):
                self._json(404, {"error": "not found"})
                return
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if length <= 0 or length > 1_000_000:
                    raise ValueError("invalid body length")
                payload = json.loads(self.rfile.read(length))
                text = str(payload.get("text") or "").strip()
                if not text:
                    raise ValueError("text is required")
                voice = str(payload.get("voice") or "af_bella").strip()
                if voice not in KOKORO.voices:
                    raise ValueError(f"unknown voice: {voice}")
                speed = float(payload.get("speed") or 1.0)
                if not 0.5 <= speed <= 2.0:
                    raise ValueError("speed must be between 0.5 and 2.0")
                lang = str(payload.get("lang") or "en-us")
                audio = synthesize(text, voice, speed, lang)
            except (ValueError, TypeError, KeyError) as exc:
                self._json(400, {"error": str(exc)})
                return
            except Exception as exc:
                self._json(500, {"error": str(exc)})
                return
            self._send(200, audio, "audio/wav")

        def log_message(self, fmt, *args):
            pass


    def main():
        global KOKORO
        parser = argparse.ArgumentParser()
        parser.add_argument("--host", default="127.0.0.1")
        parser.add_argument("--port", type=int, default=18820)
        parser.add_argument("--model", required=True)
        parser.add_argument("--voices", required=True)
        parser.add_argument("--espeak-lib", default=None)
        parser.add_argument("--espeak-data", default=None)
        args = parser.parse_args()
        KOKORO = Kokoro(
            args.model,
            args.voices,
            espeak_config=EspeakConfig(
                lib_path=args.espeak_lib, data_path=args.espeak_data
            ),
        )
        server = ThreadingHTTPServer((args.host, args.port), Handler)
        server.daemon_threads = True
        server.serve_forever()


    if __name__ == "__main__":
        main()
  '';

  espeakLib = "${lib.getLib pkgs.espeak-ng}/lib/libespeak-ng.so";
  espeakData = "${pkgs.espeak-ng}/share/espeak-ng-data";
in
{
  options.services.kokoro-tts = {
    enable = lib.mkEnableOption "Kokoro CPU text-to-speech HTTP server";

    address = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address the Kokoro HTTP server binds to.";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 18820;
      description = "Port the Kokoro HTTP server listens on.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Open the Kokoro port in the firewall.";
    };
  };

  config = lib.mkIf cfg.enable {
    networking.firewall.allowedTCPPorts = lib.optionals cfg.openFirewall [ cfg.port ];

    systemd.services.kokoro-tts = {
      description = "Kokoro text-to-speech HTTP server";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      environment = {
        ESPEAK_LIBRARY = espeakLib;
        ESPEAK_DATA_PATH = espeakData;
      };

      serviceConfig = {
        User = "kokoro-tts";
        Group = "kokoro-tts";
        StateDirectory = "kokoro-tts";
        WorkingDirectory = "/var/lib/kokoro-tts";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
        Nice = 10;
        ExecStart = "${pythonEnv}/bin/python ${server} --host ${cfg.address} --port ${toString cfg.port} --model ${model} --voices ${voices} --espeak-lib ${espeakLib} --espeak-data ${espeakData}";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    users.users.kokoro-tts = {
      isSystemUser = true;
      group = "kokoro-tts";
      home = "/var/lib/kokoro-tts";
    };
    users.groups.kokoro-tts = { };
  };
}
