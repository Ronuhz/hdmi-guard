import { Action, ActionPanel, Color, Icon, List, showToast, Toast } from "@raycast/api";
import { useCallback, useEffect, useState } from "react";
import { disableHDMI, enableHDMI, getStatus, Status } from "./hdmictl";

export default function Command() {
  const [status, setStatus] = useState<Status>();
  const [loading, setLoading] = useState(true);

  const refresh = useCallback(async () => {
    setLoading(true);
    try {
      setStatus(await getStatus());
    } catch (e) {
      await showToast({ style: Toast.Style.Failure, title: "Couldn't read status", message: String((e as Error).message) });
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const toggle = async (fn: () => Promise<unknown>, title: string) => {
    const toast = await showToast({ style: Toast.Style.Animated, title });
    try {
      await fn();
      toast.style = Toast.Style.Success;
      toast.title = `${title.replace("ing", "ed").replace("…", "")}`;
    } catch (e) {
      toast.style = Toast.Style.Failure;
      toast.message = String((e as Error).message);
    }
    await new Promise((r) => setTimeout(r, 1500));
    await refresh();
  };

  const disabled = status?.disabled ?? false;
  const actions = (
    <ActionPanel>
      {disabled ? (
        <Action title="Enable HDMI" icon={Icon.Power} onAction={() => toggle(enableHDMI, "Enabling HDMI…")} />
      ) : (
        <Action title="Disable HDMI" icon={Icon.XMarkCircle} onAction={() => toggle(disableHDMI, "Disabling HDMI…")} />
      )}
      <Action title="Refresh" icon={Icon.ArrowClockwise} shortcut={{ modifiers: ["cmd"], key: "r" }} onAction={refresh} />
    </ActionPanel>
  );

  return (
    <List isLoading={loading}>
      {status && (
        <List.Section title="HDMI Guard">
          <List.Item
            title={disabled ? "HDMI is disabled" : "HDMI is enabled"}
            subtitle={disabled ? (status.allExternal ? "All external displays blocked" : "HDMI displays blocked") : undefined}
            icon={{
              source: disabled ? Icon.XMarkCircleFilled : Icon.CheckCircle,
              tintColor: disabled ? Color.Red : Color.Green,
            }}
            accessories={[
              {
                tag: {
                  value: status.watcherRunning ? "Guard active" : "Guard off",
                  color: status.watcherRunning ? Color.Orange : Color.SecondaryText,
                },
                tooltip: "Background watcher that keeps HDMI displays off after replugging",
              },
            ]}
            actions={actions}
          />
        </List.Section>
      )}
      {status && (
        <List.Section title="Displays">
          {status.displays.map((d) => (
            <List.Item
              key={d.id}
              title={d.name}
              subtitle={d.connection}
              icon={{ source: d.builtin ? Icon.Monitor : Icon.Desktop, tintColor: d.active ? Color.Green : Color.Red }}
              accessories={[
                ...(d.hdmi ? [{ tag: { value: "HDMI", color: Color.Blue } }] : []),
                { tag: { value: d.active ? "On" : "Off", color: d.active ? Color.Green : Color.Red } },
              ]}
              actions={actions}
            />
          ))}
        </List.Section>
      )}
    </List>
  );
}
