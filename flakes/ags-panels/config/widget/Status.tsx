import AstalIO from "gi://AstalIO"
import Gtk from "gi://Gtk?version=4.0"
import { For, createState } from "ags"
import type { Accessor } from "ags"
import { execAsync } from "ags/process"
import { interval } from "ags/time"

// Severity-ordered snapshot from status-center: fleet, backups, disk, units, probes.
type Severity = "ok" | "warn" | "bad"

interface Check {
  kind: string
  severity: Severity
  name: string
  text: string
}

interface Snapshot {
  generated: number
  severity: Severity
  counts: Record<Severity, number>
  checks: Check[]
}

const POLL_MS = 60000
const STALE_MS = 5 * 60 * 1000
const MAX_ROWS = 6

const LABELS: Record<string, string> = {
  fleet: "Fleet",
  backup: "Backup",
  storage: "Disk",
  units: "Units",
  probe: "Probe",
  source: "Source",
}

const summary = (s: Snapshot | null) => {
  if (!s) return "Checking…"
  if (s.severity === "ok") return "All checks passed"
  const parts = []
  if (s.counts.bad) parts.push(`${s.counts.bad} bad`)
  if (s.counts.warn) parts.push(`${s.counts.warn} warn`)
  return parts.join(" · ")
}

const problems = (s: Snapshot | null) =>
  (s?.checks ?? []).filter((c) => c.severity !== "ok").slice(0, MAX_ROWS)

export default function Status({ shown }: { shown: Accessor<boolean> }) {
  const [snap, setSnap] = createState<Snapshot | null>(null)

  const refresh = () =>
    execAsync(["status-center"])
      .then((out) => setSnap(JSON.parse(out)))
      .catch(() => setSnap(null))

  let timer: AstalIO.Time | null = null
  shown.subscribe(() => {
    if (shown.get()) {
      if (timer) return
      refresh()
      timer = interval(POLL_MS, refresh)
    } else {
      timer?.cancel()
      timer = null
    }
  })

  return (
    <box class="section status" orientation={Gtk.Orientation.VERTICAL} spacing={4}>
      <box spacing={8}>
        <image
          iconName="media-record-symbolic"
          class={snap((s) => `status-dot ${s?.severity ?? "unknown"}`)}
        />
        <label label="Status" class="section-title" />
        <label label={snap(summary)} hexpand xalign={0} />
        <label
          class="status-meta"
          label={snap((s) => (s ? new Date(s.generated * 1000).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }) : ""))}
          visible={snap((s) => !!s && Date.now() - s.generated * 1000 > STALE_MS)}
        />
      </box>
      <For each={snap(problems)}>
        {(c: Check) => (
          <box spacing={6}>
            <image iconName="media-record-symbolic" class={`status-dot ${c.severity}`} />
            <label class="status-kind" label={LABELS[c.kind] ?? c.kind} />
            <label label={c.name} xalign={0} hexpand />
            <label class="status-text" label={c.text} />
          </box>
        )}
      </For>
    </box>
  )
}
