# Client Compatibility — Turtle WoW 1.18.1

## Executable identity in 0.4.5

Play displays Tweaked (read-only) for the 4,907,008-byte client with SHA-256 23c3aa49675dd71e30ab759c1d88f574dfa2721134aae8002399ff6af0dcb577. The stock client retains its own profile. Both keep executable patches disabled. A profile identifies bytes only and makes no stability or publisher guarantee.

VanillaFixes 1.5.3 requires the 88,576-byte loader with SHA-256 228d7bb5e3b5b0c2062d6c5f40c38c2a173e4c80d8a5d9e4077be800431b48a3 and the existing matching VfPatcher.dll. No client or loader is distributed.

## VanillaFixes startup in 0.4.4

Play once without VanillaFixes skips the loader for that attempt. It keeps dlls.txt, the saved loader preference, graphics settings and executable intact. Other client modifications may still be active. A VanillaFixes session indicates runtime activity only. Check Command-Tab for its DLL confirmation dialog. Review the list before accepting. A short session with exit code zero is inconclusive. Use Diagnostics → Export Redacted Report following a failed attempt before retrying.

## Testing updates in 0.4.3

Use Mods → Rescan files after replacing local DLLs. Keep your existing dlls.txt. The stock VanillaFixes 1.5.3 list enables three optional files. Disable missing entries before testing. After playing and exiting normally, choose Mark as working. Up to ten working sets per folder are stored locally in launcher preferences. A set includes WoW.exe, loader, patcher and ordered active DLL paths and digests. It does not cover graphics settings, runtime version or addons. Changed combinations after confirmation require a one-launch test. VanillaHelpers restrictions still apply.

Import hints cover direct PE32 imports in the installed runtime and client root. API sets and dynamic loads are excluded. Embedded versions are self-reported. A crash or nonzero loader exit cannot identify the responsible file. Disable VanillaFixes for direct launch. Managed updates retain their previous verified version for Go back. Back up manually replaced files separately.

## Local DLL inspection in 0.4.2

In Mods, listed means configured in dlls.txt. The scanner checks relative paths, PE32 type and release hashes. Unknown third-party DLLs can still run when VanillaFixes is enabled. Only use trusted files. FEX requires the 1.5.3 VanillaFixes.exe and VfPatcher.dll pair. The launcher checks nampower runtime components and warns about missing game audio and video libraries. These checks do not resolve every dynamic dependency.

Disable VanillaHelpers for normal use. The matching 1.1.2 file is experimental on 1.18.1 build 7272 and requires a fresh trial selection before Play. Changing the executable, inspected files or list invalidates that selection. File identity never authorizes binary patches. Disable VanillaFixes to launch directly.

Local DLL controls preserve load order when restoring a disabled line and back up dlls.txt in .tortoise/backups/mods. No third-party DLL is bundled.

Compatibility assessment for running a **user-supplied, clean Turtle WoW 1.18.1 client** on Apple Silicon macOS.

> [!WARNING]
> **Critical rule**: Never assume compatibility from the `"1.18.1"` version label alone. Every binary patch and DLL mod in this table is **DISABLED BY DEFAULT** until verified against the user's actual clean Turtle WoW 1.18.1 `WoW.exe` (SHA-256, PE32 headers, build string, and patch-site bytes).

---

## 1. Target Client Fingerprint (`DEC-04` — Verified (local client binary, read-only))

Inspected strictly read-only from the user's supplied clean **Turtle WoW `1.18.1-7272-Hotfix-2026-04-12`** client. Zero bytes modified in the original client folder.

| Field | Value | Evidence Status |
|---|---|---|
| Client label | Turtle WoW `1.18.1-7272-Hotfix-2026-04-12` | **Verified (local binary)** |
| `WoW.exe` SHA-256 | `6c511221c8e6a685cb2bb660ee0d5dc2b7a24ccd75f27ce03d8b81e4d4b6ee0d` | **Verified (local binary)** |
| `WoW.exe` exact byte size | `4,907,008` bytes (`0x4AE000`) | **Verified (local binary)** |
| PE architecture / subsystem | PE32 (`0x010B`), `i386` (`0x014C`), GUI (`2`), ImageBase `0x00400000`, 6 sections (`.text`, `.rdata`, `.data`, `.sxdata`, `.rsrc`, `.tdata`), TimeDateStamp `0x4510B6DB` | **Verified (local binary)** |
| PE Version Resource | `FileVersion: 1, 12, 1, 5875`, `ProductVersion: Version 1.12`, `World of Warcraft` | **Verified (local binary)** |
| Build strings in `.data` | `0x437C04`: `"1.18.1"` · `0x437BFC`: `"7272"` | **Verified (local binary)** |
| `Data/` archive layout | Flat `Data/` (no `Data/<locale>/` subfolder): `backup.MPQ`, `base.MPQ`, `dbc.MPQ`, `fonts.MPQ` (`MPQ\x1A`), `interface.MPQ`, `misc.MPQ`, `model.MPQ`, `patch.MPQ`, `patch-2.MPQ`, `patch-3.mpq`..`patch-9.mpq`, `sound.MPQ`, `speech.MPQ`, `terrain.MPQ`, `texture.MPQ`, `wmo.MPQ` | **Verified (local binary)** |
| **CRITICAL `oldClientArchives` collision** | `Data/patch-6.mpq` (`451,195,806 B`) and `Data/patch-7.mpq` (`175,256,564 B`) **exact-size match** OctoMac's `ClientStatus.oldClientArchives`! Upstream OctoMac would have silently **trashed** both active archives. | **Verified (local binary)** |
| `Data/patch-8.mpq` / `patch-9.mpq` | `484,649,075 B` / `526,490,113 B` (differ from Octo's `484,649,870 B` / `506,808,141 B`) | **Verified (local binary)** |
| Original `realmlist.wtf` | Root `realmlist.wtf` (25 B): `set realmlist <loopback>` (no `Data/*/realmlist.wtf`) | **Verified (local binary)** |
| `WTF/Config.wtf` key realm/display lines | Contains `SET realmList "<loopback>"`, `SET realmName "Tortoise WoW"`, `SET farclip "500.000000"` *(lowercase!)*, `SET gxResolution "1024x768"` | **Verified (local binary)** |
| Companion binaries & `dlls.txt` | `TurtleWoW.exe` (`16,355,608 B`, v2.2.8), `TWPatcher.exe` (`1,144,864 B`, v1.1.8.0), `twloader.dll` (`189,984 B`), `twdiscord.dll` (`36,896 B`), `dlls.txt` = `twdiscord.dll` (13 B, no BOM) | **Verified (local binary)** |
| `VanillaFixes.exe` / `d3d9.dll` / `mods/` | **NOT present** in clean client (`nampower.dll`, `UnitXP_SP3.dll`, `VanillaHelpers.dll`, `transmogfix.dll`, `OctoLogin.dll` also absent) | **Verified (local binary)** |

> **All other client root DLLs verified (SHA-256 recorded in inspection)**: `dbghelp.dll` (`72877fb0...`), `discord_game_sdk.dll` (`e49ca812...`), `DiscordOverlay.dll` (`82d82caf...`), `DivxDecoder.dll` (`ed34d37b...`), `fmod.dll` (`1e08da16...`), `ijl15.dll` (`334aa12f...`), `Scan.dll` (`a32d76f4...`), `SDL.dll` (`15537c91...`), `unicows.dll` (`22f23cc6...`).

---

## 2. Upstream Executable Patches (`OctoExe.swift` & `ExeTweaks.swift`)

**Verified (local binary, read-only)** comparison against `upstream/octomac/Sources/OctoCore/OctoExe.swift` and `ExeTweaks.swift` (Octo 1.18.1 build `7272`, Tentacle offsets). All remain **DISABLED BY DEFAULT** until runtime-tested on the MacBook Air M4 with a disposable client copy!

| Patch / Tweak | Octo Shipped Value | Turtle `1.18.1-7272` Actual Value | Byte Match? | Default Here |
|---|---|---|---|---|
| **Locale patch** (`OctoExe.swift:62-70`) | `enUS..xxYY` | `0x1B2115`, `0x253C`, slots `0..7` identical | **Exact match** | **OFF** |
| **View distance (`farClip`)** @ `0x40FED8` | `3000.0` (`0x453B8000`) | **`777.0` (`0x44424000`)** | **Differs!** | **OFF** |
| **Field of view (`fieldOfView`)** @ `0x4089B4` | `110°` (`0x3FF5BE0B`) | **`90°` / `1.570796` rad (`0x3FC90FDB`)** | **Differs!** | **OFF** |
| **Camera distance** @ `0x4089A4` | `50.0` (`0x42480000`) | `50.0` (`0x42480000`) | **Exact match** | **OFF** |
| **Grass distance** @ `0x467958` | `70.0` (`0x428C0000`) | `70.0` (`0x428C0000`) | **Exact match** | **OFF** |
| **Nameplate range** @ `0x40C448` | `41.0` (`0x42240000`) | `41.0` (`0x42240000`) | **Exact match** | **OFF** |
| **Sound in background** @ `0x3A4869` | `true` (`0x27`) | **`false` (`0x14`)** (bytes match!) | **Match (opposite default)** | **OFF** |
| **Always auto-loot** @ `0xC1ECF, 0xC2B25` | `false` (`0x74`) | `false` (`0x74`) | **Exact match** | **OFF** |
| **Config line buffer** @ VA `0x63D8B7` | `0x80` → `0x104` | Entry bytes match (`68 80 00 00 00`) | **Entry match** *(verify refs `1..3` on macOS)* | **OFF** |
| **Letter size limit** @ VA `0x5CA096` | `32 px` | Entry bytes match | **Entry match** *(cave 596 zero B)* | **OFF** |
| **`fixGetPoint` (ERROR #132)** @ VA `0x7A244F` | Enabled | Entry bytes match | **Entry match** *(cave 596 zero B)* | **OFF** |
| **`fixSkinMips` (ERROR #132)** @ VA `0x477460` | Enabled | Entry bytes match | **Entry match** *(cave 596 zero B)* | **OFF** |
| **`fixMissingTexture` (ERROR #132)** @ VA `0x448952` | Enabled | Entry bytes match | **Entry match** *(cave 596 zero B)* | **OFF** |

> `.text` tail `[0x3FEDAC..0x3FF000)` has **596 zero bytes** available for code-cave routines.
> Even though many sites match, **Tortoise enforces mandatory whole-file SHA-256 profile matching (`ADR-004`) and leaves ALL binary patches OFF by default** until verified on the MacBook Air M4.

> Notice why inspecting the binary mattered: Turtle WoW ships **`farClip = 777`**, **`fieldOfView = 90°`**, and **`soundInBackground = false`** — three defaults that differ from Octo's `WoW.exe`. Also, `twdiscord.dll` is present in `dlls.txt` (`VanillaFixes.exe` is absent), so Tortoise must **not** overwrite or delete `twdiscord.dll`, `twloader.dll`, `TurtleWoW.exe`, or `TWPatcher.exe`.

---

## 3. DLL Modifications & Performance Patches Matrix

All statuses reflect **Turtle WoW 1.18.1** verification state (all **Assumption / Unverified** and **Requires Apple Silicon macOS testing** until checked on the real client). Upstream facts are **Verified (source)** from `upstream/octomac/Sources/OctoCore/DllMods.swift:175-303` and `LauncherHome.swift:145-162`.

| Mod | Supported Build (Upstream Source) | Expected Benefit | Rosetta 2 | FEX | Known Conflicts | Install Requirements | Verification Method | Rollback Procedure | Default Here |
|---|---|---|---|---|---|---|---|---|---|
| **`VanillaFixes.exe`** | Vanilla 1.12.1-era clients (`GameLauncher.swift:336-341`) | Loads DLL mods from `dlls.txt`; handles crash/hook startup | **Unverified on Turtle 1.18.1** | **Unverified** | Triggers user consent prompt when `dlls.txt` newer than `dlls.txt.cache` | Not downloaded by OctoMac; user/client-supplied in root | Confirm file exists, launch succeeds, exit code != 1/2 | Launch `WoW.exe` directly without `VanillaFixes.exe` | **Off unless present & tested** |
| **`winerosetta.dll`** (`KitFile.winerosetta`) | WoWSilicon 3.2.2 (`11,264 B`, SHA-256 `6178fac1...`, `LauncherHome.swift:146-149`) | Emulates ARPL / FCOMP instructions Rosetta 2 skips (used by Octo anti-cheat) | **Required for Octo; Unverified if needed on clean Turtle 1.18.1** | **Not needed** (FEX handles instructions; `GameLauncher.swift:222`) | Must load first in `dlls.txt` under Rosetta 2 | Copied to `mods/winerosetta.dll`, first in `dlls.txt` | SHA-256 match + launch test on Rosetta 2 | Remove line from `dlls.txt` & delete `mods/winerosetta.dll` | **Optional / test** |
| **`nampower.dll`** | `CommunityMod` (`Emyrk/nampower` `v4.6.3`, `829,952 B`, SHA-256 `96af1722ee6b1a76cbb11e59e452fe54a83f54a3da80ae24f9c7571a0a6392fe`; previous `b869f3a3...`) | Spell queuing, combat events for addons | **Unverified on Turtle 1.18.1** | **Unverified** | Blocked if `libSiliconPatch.dll` is active in `dlls.txt` (`CommunityError.conflict`) | Root dir + `dlls.txt`; x86 PE32 DLL + SHA-256 verified | Verify SHA-256 + in-game spell queue / addon test | Restore `.previous` from `.tortoise/backups/mods/` or remove from `dlls.txt` | **OFF (opt-in)** |
| **`UnitXP_SP3.dll`** | Octo ships release 89 (`74a0a80a...`); no release feed | Distance/LoS checks, nameplate range, camera options | **Unverified on Turtle 1.18.1** | **Unverified** | Blocked by `mods/wow_turbo.dll` (`DllMods.swift:200`) | Root dir + `dlls.txt` | Confirm version/hash + addon LoS API test | Remove from `dlls.txt` & restore backup | **OFF** |
| **`VanillaHelpers.dll`** | Octo ships `1.1.2` (`1e74ddf6...`); tracks `isfir/VanillaHelpers` | Extra client APIs used by some addons / HD patches | **Unverified on Turtle 1.18.1** | **Unverified** | None recorded upstream | Root dir + `dlls.txt` | SHA-256 + launch & addon check | Restore from `previous/` or remove from `dlls.txt` | **OFF** |
| **`VanillaMultiMonitorFix.dll`** | Octo ships `7fa033e7...` | Multi-monitor startup display selection | **Unverified** | **Unverified** | None recorded upstream | Root dir + `dlls.txt` | Multi-display macOS launch check | Remove from `dlls.txt` | **OFF** |
| **`wow_turbo.dll`** | `1.13.3` (`1a3ca600...`, `athei/wow-mods` SSE zip); targets **Octo `WoW.exe` 2026-11-12** (`DllMods.swift:285-302`) | Replaces ~330 busy functions avoiding slow x87 math; crowd jitter & loading speedups | **Unverified on Turtle 1.18.1 (high mismatch risk)** | **Unverified** | Replaces UnitXP calls (blocks `UnitXP_SP3.dll`); blocks `libSiliconPatch.dll`; loads last | `mods/wow_turbo.dll` + `dlls.txt` (last) | Inspect site-match log (`Logs/wow_turbo`) + stability test | Remove from `dlls.txt` & delete DLL | **OFF (high risk)** |
| **`lexara112.dll` (Lexara)** | `CommunityMod` (`xnobus/lexara112` `1.1.0`, `1,073,152 B`, SHA-256 `c44b3a85cd390d8898b0a2e29c0810bc7da00aada193181198bb90950b69865d`) | Custom sharp text renderer; eliminates stretched font blur | **Unverified on Turtle 1.18.1** | **Unverified** | Loads last in `dlls.txt` (other `CommunityMod` entries insert before `lexara112.dll`) | Root dir + `dlls.txt` (last); x86 PE32 DLL + SHA-256 verified | Launch test, chat glyph rendering check, crash-free check | Remove from `dlls.txt` | **OFF (opt-in)** |
| **`ClassicAPI.dll`** | `CommunityMod` (`brues-code/ClassicAPI` `v1.26.1`, `4,877,312 B`, SHA-256 `aaa1ae19256ddcc75342b44c172eeff38722114c7a5b9b37cb28c26f055bea99`; previous `29af6dde...`) | Modern WoW API subset (950+ functions, 80 events, Lua 5.1) | **Unverified on Turtle 1.18.1** | **Unverified** | Must load before `lexara112.dll` | Root dir + `dlls.txt`; x86 PE32 DLL + SHA-256 verified | PE32 + SHA-256 + addon smoke test | Restore `.previous` from `.tortoise/backups/mods/` or remove from `dlls.txt` | **OFF (opt-in)** |
| **`mods/libSiliconPatch.dll`** | WoWSilicon ecosystem — written for **original 1.12.1**, not Octo (`DllMods.swift:220-225`) | WoWSilicon speed patch | **Unverified on Turtle 1.18.1** | **Unverified** | Prevents `nampower.dll` from loading; superseded by `wow_turbo` | `mods/libSiliconPatch.dll` + `dlls.txt` | Verify exact upstream repo, license, and binary compatibility | Remove from `dlls.txt` & delete DLL | **OFF** |
| **`transmogfix.dll`** | Octo-specific (built into Octo 2026-10-29 `WoW.exe`) | Octo transmog fix | **N/A (Octo-specific)** | **N/A** | Double-applies on Octo 2026-10-29+ | Excluded | Do not install; do **not** silently strip user's copy on Turtle | N/A | **EXCLUDED** |
| **`mods/OctoLogin.dll`** | Third-party Octo login router (`github.com/fmustafayaman/OctoLogin`) | Picks Octo login/world servers via fixed IPs | **N/A (Octo-specific)** | **N/A** | Routes away from user's server! | Excluded | Detect & warn user if found in client folder | Move to Trash (with user confirmation) | **EXCLUDED** |
| **`vanilla-tweaks.exe`** | WoWSilicon (`Resources/Patching/vanilla-tweaks/`, MIT `brndd`) — stock 1.12.1 patcher | Vanilla QoL exe tweaks | **Unverified on Turtle WoW 1.18.1** | **Unverified** | Hardcoded for stock 1.12.1 offsets; risks corrupting Turtle `WoW.exe` | N/A | Do not run against original `WoW.exe` | N/A | **OFF / SKIP** |
| **`libDllLdr.dll`** | WoWSilicon (`Resources/Patching/winerosetta/libDllLdr.dll`) | Patches `DivxDecoder.dll` / `DivxTac.dll` via `rundll32` | **Unverified on Turtle WoW 1.18.1** | **Unverified** | Unknown interaction with Turtle `1.18.1-7272` | Test on disposable copy only | Launch test + `DivxDecoder.dll` check | Restore original DLL | **OFF / EVALUATE** |
| **`rosettax87`** | WoWSilicon (`Resources/Patching/rosettax87/`) | Legacy x87 JIT for Rosetta 2 | **Skipped** | N/A | Superseded by MIT `x87sidecar` `v1.7.0`; **no license file in repo** | N/A | Do not bundle | N/A | **EXCLUDED** |
| **`dxvk-kosmickrisp/d3d9.dll` (`dxvk32.dll`)** | WoWSilicon `Preview3.3.0` (`20,064,716 B`, SHA-256 `2a8f5f76a0332665623c96bef0669f5a8ca2de55297f76cf0fcb00951f1ddfab`, zlib) | DXVK 3.1.1 D3D9→Vulkan via KosmicKrisp | N/A | **Pinned opt-in (`0.3.0`)** | Existing client `d3d9.dll` is preserved | Extracted as `dxvk32.dll` in `Runtime/wine-fex-r18`; enabled via `fexRendererV2` | Visual/FPS check on Apple Silicon macOS 26.5+ | Switch renderer back to Metal (`MTLd3D`) | **OFF (opt-in)** |

---

## 4. Tortoise `0.3.0` Community Mods & Non-Binary Tweaks (`Sources/TortoiseCore/Community.swift`)

- **`CommunityMod`**: Only `ClassicAPI v1.26.1`, `nampower v4.6.3`, and `lexara112 1.1.0` are offered as opt-in, NOT installed and OFF by default. Downloads verify exact size, x86 PE32 DLL (`!isPE32Plus`), and SHA-256; unknown existing DLLs are preserved as `.protected`; `dlls.txt` edits are backed up to `.tortoise/backups/mods/` and previous DLLs are saved as `.previous`; `nampower` vs `libSiliconPatch.dll` conflict is enforced; `lexara112.dll` always loads last.
- **`ClientTweak`**: Non-binary `WTF/Config.wtf` allowlist only (`gxVSync`, `gxTripleBuffer`, `hardwareCursor`, `cameraSmoothStyle`, `showGameTips` with values `"0"`/`"1"`). Backs up originals via `RealmlistManager.ensureOriginalBackups(in:)` before writing. `WoW.exe` remains completely untouched.

---

## 5. Supply-Chain Note on Upstream Mod Releases

**Verified (source)** (`upstream/octomac/Sources/OctoCore/DllMods.swift:235`):
> *"No one checks a new release before it's offered."*

GitHub releases API provides size + SHA-256 verification against the GitHub host, which protects against CDN corruption/tampering in transit — it does **not** perform human code review or guarantee compatibility with a new client build. For this launcher, mods remain opt-in, manually triggered, backed up in `previous/`, and clearly marked as unverified until confirmed for Turtle WoW 1.18.1.

---

## 6. Verification Workflow When Real Client Arrives (`DEC-04`)

1. Run read-only `ClientInspector` against user's clean Turtle WoW 1.18.1 folder (record `WoW.exe` SHA-256, size, PE headers, version resource, build string, `Data/` listing, `realmlist.wtf`).
2. Test launching completely **clean** (no `VanillaFixes.exe`, no `OctoExe`, no `ExeTweaks`, no optional DLL mods) under Rosetta 2 + Wine 11.13 + MTLd3D (and D9VK if configured).
3. Test `winerosetta.dll` only if Rosetta 2 hits unsupported instruction traps (verify if Turtle 1.18.1 triggers them).
4. Evaluate each optional DLL mod **one at a time** on a disposable copy of the client, recording pass/fail, Rosetta 2 vs FEX behavior, conflicts, and rollback check in this table.
