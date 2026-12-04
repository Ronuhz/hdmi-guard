import { environment, getPreferenceValues } from "@raycast/api";
import { execFile } from "child_process";
import { chmodSync } from "fs";
import { join } from "path";

export type Display = {
  id: number;
  name: string;
  builtin: boolean;
  hdmi: boolean;
  connection: string;
  active: boolean;
};

export type Status = {
  ok: true;
  disabled: boolean;
  allExternal: boolean;
  watcherRunning: boolean;
  displays: Display[];
};

type Result = { ok: boolean; error?: string; disabledDisplays?: string[]; enabledDisplays?: string[] };

function run<T>(args: string[]): Promise<T> {
  const bin = join(environment.assetsPath, "hdmictl");
  try {
    chmodSync(bin, 0o755);
  } catch {
    // ignore
  }
  return new Promise((resolve, reject) => {
    execFile(bin, args, { timeout: 20000 }, (error, stdout) => {
      let parsed: (T & { ok?: boolean; error?: string }) | undefined;
      try {
        parsed = JSON.parse(stdout);
      } catch {
        // fall through
      }
      if (parsed && parsed.ok === false) return reject(new Error(parsed.error ?? "Unknown error"));
      if (parsed) return resolve(parsed);
      reject(error ?? new Error("Could not read helper output"));
    });
  });
}

export const getStatus = () => run<Status>(["status"]);

export function disableHDMI() {
  const { target } = getPreferenceValues<{ target: "hdmi" | "all" }>();
  return run<Result>(target === "all" ? ["disable", "--all-external"] : ["disable"]);
}

export const enableHDMI = () => run<Result>(["enable"]);
