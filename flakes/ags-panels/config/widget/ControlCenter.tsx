import app from "ags/gtk4/app"
import Astal from "gi://Astal?version=4.0"
import Gtk from "gi://Gtk?version=4.0"
import Gdk from "gi://Gdk?version=4.0"
import Header from "./Header"
import Network from "./Network"
import Bluetooth from "./Bluetooth"
import Audio from "./Audio"
import Brightness from "./Brightness"
import PowerProfile from "./PowerProfile"
import Battery from "./Battery"
import Media from "./Media"
import Comin from "./Comin"
import Status from "./Status"
import Ollama from "./Ollama"
import { dismiss } from "./Overlay"
import { createState } from "ags"

export default function ControlCenter() {
  const { TOP, RIGHT } = Astal.WindowAnchor
  const [shown, setShown] = createState(false)

  return (
    <window
      visible={false}
      name="control-center"
      namespace="control-center"
      anchor={TOP | RIGHT}
      layer={Astal.Layer.TOP}
      keymode={Astal.Keymode.ON_DEMAND}
      marginTop={6}
      marginRight={6}
      application={app}
      onNotifyVisible={(self) => setShown(self.visible)}
    >
      <Gtk.EventControllerKey
        onKeyPressed={(_, keyval) => {
          if (keyval === Gdk.KEY_Escape) dismiss()
          return false
        }}
      />
      {/* GTK4 windows keep their largest size; START keeps the panel at its content height */}
      <box
        orientation={Gtk.Orientation.VERTICAL}
        valign={Gtk.Align.START}
        spacing={8}
        css="padding: 16px;"
        widthRequest={400}
      >
        <Header />
        <Status shown={shown} />
        <Comin shown={shown} />
        <Ollama shown={shown} />
        <Network />
        <Audio />
        <Brightness />
        <Bluetooth />
        <PowerProfile />
        <Battery />
        <Media />
      </box>
    </window>
  )
}
