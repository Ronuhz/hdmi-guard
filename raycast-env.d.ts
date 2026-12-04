/// <reference types="@raycast/api">

/* 🚧 🚧 🚧
 * This file is auto-generated from the extension's manifest.
 * Do not modify manually. Instead, update the `package.json` file.
 * 🚧 🚧 🚧 */

/* eslint-disable @typescript-eslint/ban-types */

type ExtensionPreferences = {
  /** What to Disable - Which displays Disable HDMI turns off. */
  "target": "hdmi" | "all"
}

/** Preferences accessible in all the extension's commands */
declare type Preferences = ExtensionPreferences

declare namespace Preferences {
  /** Preferences accessible in the `disable-hdmi` command */
  export type DisableHdmi = ExtensionPreferences & {}
  /** Preferences accessible in the `enable-hdmi` command */
  export type EnableHdmi = ExtensionPreferences & {}
  /** Preferences accessible in the `hdmi-status` command */
  export type HdmiStatus = ExtensionPreferences & {}
}

declare namespace Arguments {
  /** Arguments passed to the `disable-hdmi` command */
  export type DisableHdmi = {}
  /** Arguments passed to the `enable-hdmi` command */
  export type EnableHdmi = {}
  /** Arguments passed to the `hdmi-status` command */
  export type HdmiStatus = {}
}

