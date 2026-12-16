{ pkgs }:
pkgs.writers.writePython3Bin "security-mode" {
  libraries = with pkgs.python3Packages; [ paho-mqtt ];
  doCheck = false;
} ''
  import argparse
  import json
  import logging
  import os
  import sys
  import time
  import urllib.request
  from datetime import datetime
  from pathlib import Path

  import paho.mqtt.client as mqtt

  STATE_TOPIC = "home/security/mode/state"
  SET_TOPIC = "home/security/mode/set"
  SOURCE_TOPIC = "home/security/mode/source"
  AVAIL_TOPIC = "home/security/status"
  DISCOVERY = "homeassistant"
  DEVICE = {
      "identifiers": ["security_mode"],
      "name": "Home Security",
      "manufacturer": "homelab",
      "model": "alert modes",
  }

  log = logging.getLogger("security-mode")


  def credential(name):
      folder = os.environ.get("CREDENTIALS_DIRECTORY")
      path = Path(folder, name) if folder else None
      if not path or not path.exists():
          raise SystemExit(f"missing credential: {name}")
      return path.read_text().strip()


  class Modes:
      def __init__(self, cfg):
          self.cfg = cfg
          self.token = credential("ha-token")
          self.mqtt_password = credential("mqtt-password")
          self.modes = cfg["modes"]
          self.path = Path(cfg["state_dir"], "state.json")
          saved = self.load()
          self.override = bool(saved.get("override"))
          self.mode = saved.get("mode") if saved.get("mode") in self.modes else cfg["auto"]["home_dark"]
          self.presence = saved.get("presence")
          self.client = None

      def load(self):
          try:
              return json.loads(self.path.read_text())
          except (OSError, ValueError):
              return {}

      def save(self):
          body = {"override": self.override, "mode": self.mode, "presence": self.presence}
          tmp = self.path.with_suffix(".tmp")
          tmp.write_text(json.dumps(body))
          tmp.replace(self.path)

      def ha(self, path, payload=None):
          url = self.cfg["ha_url"].rstrip("/") + path
          data = json.dumps(payload).encode() if payload is not None else None
          request = urllib.request.Request(url, data=data, method="POST" if data else "GET")
          request.add_header("Authorization", "Bearer " + self.token)
          if data:
              request.add_header("Content-Type", "application/json")
          with urllib.request.urlopen(request, timeout=15) as response:
              body = response.read().decode()
          return json.loads(body) if body else {}

      def state(self, entity):
          try:
              return self.ha("/api/states/" + entity).get("state")
          except Exception as error:
              log.warning("state read failed for %s: %s", entity, error)
              return None

      def publish(self, payload, topic=STATE_TOPIC, retain=True):
          if self.client:
              self.client.publish(topic, payload, qos=1, retain=retain)

      def announce(self):
          select = {
              "name": "Security Mode",
              "object_id": "security_mode",
              "unique_id": "security_mode",
              "command_topic": SET_TOPIC,
              "state_topic": STATE_TOPIC,
              "options": self.modes,
              "icon": "mdi:shield-alert",
              "availability_topic": AVAIL_TOPIC,
              "device": DEVICE,
          }
          source = {
              "name": "Security Mode Source",
              "object_id": "security_mode_source",
              "unique_id": "security_mode_source",
              "state_topic": SOURCE_TOPIC,
              "availability_topic": AVAIL_TOPIC,
              "icon": "mdi:account-cog",
              "device": DEVICE,
          }
          self.publish(
              json.dumps(select),
              topic=f"{DISCOVERY}/select/security_mode/config",
          )
          self.publish(
              json.dumps(source),
              topic=f"{DISCOVERY}/sensor/security_mode_source/config",
          )

      def apply(self, mode, source, reason=None):
          changed = mode != self.mode
          self.mode = mode
          self.publish(mode)
          self.publish(source.capitalize(), topic=SOURCE_TOPIC)
          self.save()
          log.info("mode %s (%s) %s", mode, source, reason or "")
          if changed and reason and source == "auto":
              self.suggest(mode, reason)

      def suggest(self, mode, reason):
          try:
              self.ha(
                  "/api/services/persistent_notification/create",
                  {
                      "title": f"Home Security: {mode}",
                      "message": f"{reason} Security mode is now {mode}. Override from the Home Security dashboard if that is wrong.",
                      "notification_id": "security_mode",
                  },
              )
          except Exception as error:
              log.warning("no notification: %s", error)

      def desired(self):
          try:
              tracker = self.ha("/api/states/" + self.cfg["presence_entity"])
          except Exception as error:
              log.warning("presence read failed: %s", error)
              return None, self.mode
          presence = tracker.get("state")
          stamp = tracker.get("last_updated")
          if not presence or not stamp:
              return None, self.mode
          age = time.time() - datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp()
          if age > self.cfg["presence_max_age"]:
              log.warning("presence %s stale by %.0fs, holding %s", presence, age, self.mode)
              return None, self.mode
          sun = self.state("sun.sun")
          away = presence not in (None, "home")
          if away:
              return presence, self.cfg["auto"]["away"]
          if sun == "below_horizon":
              return presence, self.cfg["auto"]["home_dark"]
          return presence, self.cfg["auto"]["home"]

      def connect(self):
          client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="security-mode")
          client.username_pw_set(self.cfg["mqtt_user"], self.mqtt_password)
          client.will_set(AVAIL_TOPIC, "offline", qos=1, retain=True)
          client.on_connect = self.on_connect
          client.on_message = self.on_message
          client.reconnect_delay_set(5, 60)
          client.connect_async(self.cfg["mqtt_host"], self.cfg["mqtt_port"], 30)
          self.client = client
          client.loop_start()

      def on_connect(self, client, userdata, flags, reason_code, properties):
          try:
              log.info("mqtt connected: %s", reason_code)
              client.subscribe(SET_TOPIC, qos=1)
              self.announce()
              self.publish(self.mode)
              self.publish("Override" if self.override else "Auto", topic=SOURCE_TOPIC)
              self.publish("online", topic=AVAIL_TOPIC)
          except Exception as error:
              log.exception("connect handler failed: %s", error)

      def on_message(self, client, userdata, message):
          try:
              payload = message.payload.decode().strip()
              if payload not in self.modes:
                  log.warning("ignored mode %r", payload)
                  return
              if payload == self.mode and self.override:
                  return
              self.override = True
              self.apply(payload, "manual", "Set by hand.")
          except Exception as error:
              log.exception("command failed: %s", error)

      def run(self):
          self.connect()
          while True:
              try:
                  presence, desired = self.desired()
              except Exception as error:
                  log.warning("presence poll failed: %s", error)
                  time.sleep(self.cfg["poll_seconds"])
                  continue
              if presence is not None and presence != self.presence:
                  was = self.presence
                  self.presence = presence
                  self.override = False
                  if was is None:
                      self.apply(desired, "auto")
                  else:
                      reason = (
                          "Phone left home." if desired == self.cfg["auto"]["away"] else "Phone is home."
                      )
                      self.apply(desired, "auto", reason)
              elif not self.override and desired != self.mode:
                  self.apply(desired, "auto", "Presence or daylight changed.")
              time.sleep(self.cfg["poll_seconds"])


  def main():
      parser = argparse.ArgumentParser()
      parser.add_argument("--config", required=True)
      args = parser.parse_args()
      logging.basicConfig(
          level=logging.INFO,
          format="%(asctime)s %(levelname)s %(message)s",
          stream=sys.stdout,
      )
      with open(args.config) as handle:
          cfg = json.load(handle)
      Modes(cfg).run()


  if __name__ == "__main__":
      main()
''
