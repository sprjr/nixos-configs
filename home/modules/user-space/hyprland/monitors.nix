{
  config,
  pkgs,
  lib,
  ...
}:

with lib;

# Per-host monitor descriptors, plus the persistent headless output and mon-remote/mon-local.
let
  cfg = config.patrick.home.hyprland;
  streamCfg = cfg.streaming;

  hyprPkg = config.wayland.windowManager.hyprland.package;

  # `uwsm finalize` (exec-once) already exports this into the session; this loop is a
  # fallback for scripts invoked outside that env (Sunshine's prep-cmd, SSH).
  findInstance = ''
    if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
      for d in /run/user/"$(id -u)"/hypr/*/; do
        [ -S "''${d}.socket.sock" ] && {
          export HYPRLAND_INSTANCE_SIGNATURE
          HYPRLAND_INSTANCE_SIGNATURE=$(basename "$d")
          break
        }
      done
    fi
    if [ -z "''${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
      echo "$0: no running Hyprland instance found" >&2
      exit 1
    fi
  '';

  dpms = action: output: "hyprctl dispatch 'hl.dsp.dpms({ action = \"${action}\", monitor = \"${output}\" })'";

  runtimeNameFile = ''"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr-streaming-output"'';

  # Window address -> workspace snapshot taken by mon-remote, consumed by mon-local.
  windowStateFile = ''"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr-streaming-windows.json"'';

  # Pinned so Sunshine's output_name can reference it.
  headlessName = "HEADLESS-STREAM";

  # The ",preferred,auto,auto" catch-all (empty output name) is not re-applied at runtime,
  # so only named descriptors are.
  named = filter (m: !(hasPrefix "," m));

  # "output,mode,position,scale" or "output,disable" -> hl.monitor spec.
  toMonitorSpec =
    m:
    let
      f = splitString "," m;
    in
    if elemAt f 1 == "disable" then
      {
        output = elemAt f 0;
        disabled = true;
      }
    else
      {
        output = elemAt f 0;
        mode = elemAt f 1;
        position = elemAt f 2;
        scale = elemAt f 3;
      };

  # Lua chunk for `hyprctl eval` re-applying the named descriptors.
  evalMonitors =
    ms:
    concatMapStringsSep " " (m: "hl.monitor(${generators.toLua { multiline = false; } (toMonitorSpec m)})") (
      named ms
    );

  # NVIDIA EINVAL commit loop on 0.57 (aquamarine #472); drop once nixpkgs ships aquamarine PR #477.
  # One output at a time (disabling all drops to FALLBACK); re-enable needs explicit disabled = false.
  toLuaLine = generators.toLua { multiline = false; };
  loopSpecs = filter (s: elem s.output cfg.commitLoopOutputs) (map toMonitorSpec (named cfg.monitors));
  # hyprctl from a user unit, not hl.timer: the in-config timers did not fire on cold boot.
  cycleOutput = s: ''
    hyprctl eval ${escapeShellArg "hl.monitor(${toLuaLine { output = s.output; disabled = true; }})"}
    sleep 0.5
    hyprctl eval ${escapeShellArg "hl.monitor(${toLuaLine (s // { disabled = false; })})"}
  '';
  commitLoopFix = pkgs.writeShellApplication {
    name = "hyprland-commit-loop-fix";
    runtimeInputs = [
      hyprPkg
      pkgs.coreutils
    ];
    text = ''
      ${findInstance}
      sleep 1
      ${concatMapStrings cycleOutput loopSpecs}
    '';
  };

  # The unit re-enters mon-local; the flag it exports stops the recursion.
  restartCommitLoopFix = optionalString (loopSpecs != [ ]) ''
    if [ -z "''${MON_LOCAL_SKIP_COMMIT_LOOP_FIX:-}" ]; then
      systemctl --user restart hyprland-commit-loop-fix.service \
        || echo "mon-local: hyprland-commit-loop-fix restart failed" >&2
    fi
  '';

  # Non-streaming fallback: re-applies `monitors` verbatim (original enable/disable mechanism).
  monLocalStatic = pkgs.writeShellApplication {
    name = "mon-local";
    runtimeInputs = [
      hyprPkg
      pkgs.systemd
    ];
    text = ''
      ${findInstance}
      hyprctl eval ${escapeShellArg (evalMonitors cfg.monitors)}
      ${restartCommitLoopFix}
    '';
  };

  # Idempotent, never destroys the output. The name is pinned via headlessName so
  # Sunshine's static output_name resolves to it.
  headlessOutputSetup = pkgs.writeShellApplication {
    name = "hyprland-headless-output-setup";
    runtimeInputs = [
      hyprPkg
      pkgs.jq
    ];
    text = ''
      ${findInstance}
      existing=$(hyprctl monitors all -j | jq -r --arg n ${escapeShellArg headlessName} '.[] | select(.name == $n) | .name' | head -n1)
      if [ -z "$existing" ]; then
        hyprctl output create headless ${headlessName}
        existing=$(hyprctl monitors all -j | jq -r --arg n ${escapeShellArg headlessName} '.[] | select(.name == $n) | .name' | head -n1)
      fi
      if [ -z "$existing" ]; then
        echo "hyprland-headless-output-setup: failed to create/find ${headlessName}" >&2
        exit 1
      fi
      hyprctl eval "hl.monitor({ output = \"$existing\", mode = \"${streamCfg.resolution}\", position = \"auto\", scale = 1 })"
      echo "$existing" > ${runtimeNameFile}
    '';
  };

  monRemoteStreaming = pkgs.writeShellApplication {
    name = "mon-remote";
    runtimeInputs = [
      hyprPkg
      pkgs.jq
    ];
    text = ''
      ${findInstance}
      headless=$(cat ${runtimeNameFile} 2>/dev/null || true)
      if [ -z "$headless" ]; then
        echo "mon-remote: no headless output recorded -- is hyprland-headless-output.service running?" >&2
        exit 1
      fi
      # Record pre-session workspaces; kept from the first remon if run repeatedly.
      if [ ! -f ${windowStateFile} ]; then
        hyprctl clients -j \
          | jq '[.[] | select(.workspace.id > 0 and .workspace.id != ${toString streamCfg.workspace}) | {address, ws: .workspace.id}]' \
          > ${windowStateFile}
      fi
      hyprctl dispatch "hl.dsp.dpms({ action = \"on\", monitor = \"$headless\" })" || true
      hyprctl dispatch "hl.dsp.focus({ monitor = \"$headless\" })"
      hyprctl dispatch 'hl.dsp.focus({ workspace = ${toString streamCfg.workspace} })'
      ${optionalString streamCfg.bigPicture ''
        # Re-home Big Picture off the workspace-1 steam rule.
        hyprctl dispatch 'hl.dsp.exec_cmd("steam -bigpicture")'
        for _ in $(seq 1 60); do
          hyprctl dispatch 'hl.dsp.window.move({ window = "class:^(steam)$", workspace = ${toString streamCfg.workspace}, follow = false })' >/dev/null 2>&1 || true
          hyprctl clients -j | jq -e '.[] | select(.class == "steam" and .workspace.id == ${toString streamCfg.workspace})' >/dev/null && break
          sleep 0.25
        done
      ''}
      ${concatMapStringsSep "\n      " (dpms "off") streamCfg.physicalOutputs}
    '';
  };

  monLocalStreaming = pkgs.writeShellApplication {
    name = "mon-local";
    runtimeInputs = [
      hyprPkg
      pkgs.jq
      pkgs.systemd
    ];
    text = ''
      ${findInstance}
      headless=$(cat ${runtimeNameFile} 2>/dev/null || true)
      ${concatMapStringsSep "\n      " (dpms "on") streamCfg.physicalOutputs}
      ${optionalString (
        streamCfg.primaryOutput != ""
      ) "hyprctl dispatch 'hl.dsp.focus({ monitor = \"${streamCfg.primaryOutput}\" })'"}
      if [ -n "$headless" ]; then
        # Move windows off the headless output: recorded workspace, else the now-focused one.
        headless_id=$(hyprctl monitors all -j | jq -r --arg n "$headless" '.[] | select(.name == $n) | .id')
        fallback=$(hyprctl activeworkspace -j | jq -r '.id')
        saved=$(cat ${windowStateFile} 2>/dev/null || echo '[]')
        if [ -n "$headless_id" ]; then
          hyprctl clients -j \
            | jq -r --argjson m "$headless_id" '.[] | select(.monitor == $m) | .address' \
            | while read -r addr; do
                ws=$(jq -r --arg a "$addr" '.[] | select(.address == $a) | .ws' <<<"$saved")
                [ -n "$ws" ] || ws=$fallback
                hyprctl dispatch "hl.dsp.window.move({ window = \"address:$addr\", workspace = $ws, follow = false })" || true
              done
        fi
        rm -f ${windowStateFile}
        hyprctl dispatch "hl.dsp.dpms({ action = \"off\", monitor = \"$headless\" })" || true
      fi
      ${restartCommitLoopFix}
    '';
  };
  monLocal = if streamCfg.enable then monLocalStreaming else monLocalStatic;
in
{
  options.patrick.home.hyprland.commitLoopOutputs = mkOption {
    type = types.listOf types.str;
    default = [ ];
    description = ''
      Named outputs cycled off/on once at startup to clear the 0.57 NVIDIA EINVAL commit loop
      (aquamarine #472). Each must have a descriptor in `monitors`.
    '';
    example = [ "DP-1" ];
  };

  config = mkIf cfg.enable {
    wayland.windowManager.hyprland.settings.monitor = map toMonitorSpec cfg.monitors;

    home.packages = if streamCfg.enable then [ monRemoteStreaming monLocal ] else [ monLocal ];

    systemd.user.services.hyprland-commit-loop-fix = mkIf (loopSpecs != [ ]) {
      Unit = {
        Description = "Cycle outputs stuck in the 0.57 NVIDIA EINVAL commit loop";
        PartOf = [ "hyprland-session.target" ];
        After = [ "hyprland-session.target" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        Environment = [ "MON_LOCAL_SKIP_COMMIT_LOOP_FIX=1" ];
        # Cycle outputs, then re-apply the layout via mon-local.
        ExecStart = [
          (getExe commitLoopFix)
          (getExe monLocal)
        ];
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };

    systemd.user.services.hyprland-headless-output = mkIf streamCfg.enable {
      Unit = {
        Description = "Create the persistent headless output used by mon-remote/Sunshine";
        PartOf = [ "hyprland-session.target" ];
        After = [ "hyprland-session.target" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = getExe headlessOutputSetup;
      };
      Install.WantedBy = [ "hyprland-session.target" ];
    };
  };
}
