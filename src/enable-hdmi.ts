import { showHUD, showToast, Toast } from "@raycast/api";
import { enableHDMI } from "./hdmictl";

export default async function Command() {
  try {
    const { enabledDisplays = [] } = await enableHDMI();
    await showHUD(enabledDisplays.length ? `HDMI enabled · ${enabledDisplays.join(", ")} back on` : "HDMI enabled");
  } catch (e) {
    await showToast({ style: Toast.Style.Failure, title: "Couldn't enable HDMI", message: String((e as Error).message) });
  }
}
