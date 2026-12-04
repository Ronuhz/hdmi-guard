import { showHUD, showToast, Toast } from "@raycast/api";
import { disableHDMI } from "./hdmictl";

export default async function Command() {
  try {
    const { disabledDisplays = [] } = await disableHDMI();
    await showHUD(
      disabledDisplays.length
        ? `HDMI disabled · ${disabledDisplays.join(", ")} turned off`
        : "HDMI disabled · it will stay off when a display is plugged in",
    );
  } catch (e) {
    await showToast({ style: Toast.Style.Failure, title: "Couldn't disable HDMI", message: String((e as Error).message) });
  }
}
