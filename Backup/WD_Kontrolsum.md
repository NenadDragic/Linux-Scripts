# WD Kontrolsum

Creates and checks MD5 checksum lists per device ("enhed") on the LUKS-encrypted WD Elements backup drive. Each folder in `NetBackup/` is one device (one machine), and `DashCam` and `Dragic` are one device each. For every device the script writes a dated list in `md5sum` format to `<drive>/Kontrolsummer/<device>/<device>_<YYYY-MM-DD>.md5`. It is incremental: size and modification time of every file are cached, so only new or changed files are hashed, and a new dated list is only written when something in the device has changed. Old lists are never deleted or overwritten. `WD_Backup.sh` runs it automatically after copying.

---

## Usage

```console
chmod +x WD_Kontrolsum.sh
sudo ./WD_Kontrolsum.sh [options]
```

Options:

| Option | Meaning |
| --- | --- |
| *(none)* | Update the checksum lists for all devices (incremental) |
| `--kun NAME` | Only one device (e.g. `Debian-Laptop`) or one top folder (`NetBackup`, `DashCam`, `Dragic`) |
| `--fuld` | Hash every file again, ignoring the cache |
| `--tjek` | Re-read the files and check them against the newest list per device with `md5sum -c --quiet`. Shows only changed, missing or corrupted files. Writes nothing |
| `--maal PATH`, `--mål PATH` | Use `PATH` as the drive root instead of the mounted WD drive, e.g. `/media/veracrypt1` with `--tjek` to check the second copy against the same lists. No root required |
| `--hjaelp`, `--hjælp`, `-h` | Print the help text and exit |

Check a single list by hand (from the drive root, because the paths in the list are relative to it):

```console
cd /media/nenad/wd-backup-data
md5sum -c --quiet Kontrolsummer/Debian-Laptop/Debian-Laptop_2026-12-25.md5
```

Prerequisites:

- The WD drive must be mounted (found by `FS_UUID`), unless `--maal` is given. The script does not unlock or mount the drive itself; `WD_Backup.sh` does that before calling it.
- Should be run as root (or via `WD_Backup.sh`), so every folder can be read. Without root, unreadable folders are skipped with a warning.
- Dependency check: sources the shared `lib/require_tools.sh` and stops with an `apt install` hint if any of these are missing: `python3`, `md5sum`, `findmnt`

### Configuration (top of script)

| Variable | Default | Meaning |
| --- | --- | --- |
| `FS_UUID` | `8154462f-dffc-481a-b95f-37f048a3236a` | UUID of the filesystem inside the LUKS container (same as in `WD_Backup.sh`) |
| `ENHED_MAPPER` | `NetBackup/*`, `DashCam`, `Dragic` | Device definitions. `X/*` means every subfolder of `X` is a device |
| `KS_MAPPE` | `Kontrolsummer` | Folder on the drive for the lists and the cache |
| `UDELAD_MAPPER` | `#recycle @eaDir #snapshot lost+found` | Folders that are never devices and are never walked; the same as the rsync excludes in `WD_Backup.sh` |
| `UDELAD_FILER` | `.DS_Store Thumbs.db` | Files left out of the lists, also as in `WD_Backup.sh` |
| `SEED_FIL` | `Kontrolsummer/kontrolsummer-2026-12-25.tsv` | Full checksum run from 24–25 December 2026, used once as the starting cache |

### Files on the drive

```
<drive>/Kontrolsummer/
  ├── <device>/<device>_<YYYY-MM-DD>.md5   dated lists, one per change
  └── .cache/<device>.tsv                  md5 <tab> size <tab> mtime_ns <tab> path
```

Each list starts with four `#` comment lines (device, time, file count and total size, check command), which `md5sum -c` ignores. Paths are relative to the drive root. Paths containing `\` or a newline are written the way `md5sum` itself writes them (leading `\`, escaped characters).

---

## What the Script Does

### Step 1 – Parse options and set up the log

Writes `~/wd-backup-logs/wd-kontrolsum-<YYYYMMDD-HHMMSS>.log` in the home directory of the invoking user (`SUDO_USER`), falling back to `/tmp` if that folder can't be created or written to (it is owned by root when `WD_Backup.sh` has created it).

### Step 2 – Find the drive and the devices

Uses `--maal`, or else the mount point of `FS_UUID`. Builds the device list from `ENHED_MAPPER` and filters it with `--kun`, matching either the device name or its top folder.

### Step 3a – Check (`--tjek`)

For each device, takes the newest list (sorted byte-wise, so `<device>_<date>_<time>.md5` comes after `<device>_<date>.md5`) and runs `md5sum -c --quiet` from the drive root. Prints up to 50 failing lines per device and writes all of them to the log. Exits `1` if any device failed.

### Step 3b – Update (default)

For each device, an embedded Python part:

1. Loads the cache `.cache/<device>.tsv`. If there is none yet, seeds it from `SEED_FIL`, but only for files whose size matches and whose modification time is older than the seed file.
2. Walks the device folder (sorted, regular files only; symlinks, special files and the `UDELAD_*` folders and files are skipped). A file whose size and `mtime_ns` match the cache reuses its MD5; every other file is hashed. With `--fuld` the cache is ignored.
3. Writes the new cache to a temporary file and renames it into place, so the cache is never half-written.
4. Compares the new list with the newest existing list (ignoring comment lines). Status is `NY` (no list yet), `UÆNDRET` (identical, no new file) or `OPDATERET`. For `NY` and `OPDATERET` it writes `<device>_<date>.md5`, or `<device>_<date>_<HHMMSS>.md5` if a list for today already exists.

Read errors are logged and counted; the device is then marked with `*` in the summary and the exit code becomes `1`.

### Step 4 – Ownership and summary

When run with `sudo`, `chown -R` gives `Kontrolsummer/` to the invoking user. Prints a table of device / status / files / hashed / list and the log path.

---

## Notes

- **Exit code.** `0` if every device was processed without errors (or, with `--tjek`, every check passed); `1` otherwise; `2` for an unknown option.
- **Speed.** The first full hash of the drive (about 7.7 TB) took about 12 hours. Normal runs only hash what the backup changed, usually a few minutes. `--fuld` and `--tjek` read everything again.
- **Nothing is deleted.** Old lists stay on the drive. Files that disappear from a device simply don't appear in its next list.
- **Same size and time, different content.** A file changed without its size or modification time changing is not re-hashed in a normal run. `--tjek` (or `--fuld`) finds it.
- **Second copy.** The lists exist only on the WD drive. To check the VeraCrypt copy, run `--tjek --maal /media/veracrypt1` while both drives are mounted.
- **Lists for the NAS.** The script can also make lists for the source shares on the NAS. Make a folder with symlinks to the mounted shares and use it as `--maal`; the lists and the cache then go in its `Kontrolsummer/` folder:
  ```console
  mkdir -p ~/nas-kontrolsum
  for d in NetBackup Dragic DashCam; do ln -sfn /mnt/$d ~/nas-kontrolsum/$d; done
  ./WD_Kontrolsum.sh --maal ~/nas-kontrolsum
  ```
  Top folders are followed even when they are symlinks (`find -H`). Because the excluded folders and files are the same as in `WD_Backup.sh`, the paths in the NAS lists and the drive lists are the same, so the two can be compared with `diff` (after removing the `#` lines). The first run over the network reads everything (about 95 MB/s over CIFS).
- **Language.** Console output, log lines and comments are in Danish.
