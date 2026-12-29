# WD Sammenlign

1:1 comparison of the NAS and the backup drives by MD5. For every location given on the command line, the script hashes all files under `DashCam/`, `Dragic/` and `NetBackup/`, then compares the locations path by path and writes a result file plus one `md5sum`-format list per location. It only reads from the locations it compares; everything it writes goes to a work folder (default `~/wd-1til1`).

Where [WD_Kontrolsum.sh](WD_Kontrolsum.md) keeps incremental checksum lists *on* the WD drive, this script is the full, independent check across all copies: NAS, 12 TB WD drive and 10 TB VeraCrypt drive.

---

## Usage

```console
chmod +x WD_Sammenlign.sh
./WD_Sammenlign.sh [options] NAME=ROOT [NAME=ROOT ...]
```

Typical run (all three locations mounted):

```console
tmux new -s sammenlign
./WD_Sammenlign.sh nas=/mnt 12tb=/mnt/backup 10tb=/media/veracrypt1 \
    --kopier /mnt/Dragic/Kontrolsummer-1til1/$(date +%F)
```

Options:

| Option | Meaning |
| --- | --- |
| `NAME=ROOT` | A location to compare. `NAME` (letters, digits, `_`, `-`) names its files in the work folder; `ROOT` is the folder that contains `DashCam/`, `Dragic/` and `NetBackup/`. At least one is required |
| `--arbejd DIR` | Work folder for `.tsv`, status, error and result files (default `~/wd-1til1`) |
| `--traade N`, `--tråde N` | Hash threads per location (default `4`) |
| `--kun-sammenlign` | Skip hashing and only compare the `NAME.tsv` files that already exist |
| `--kopier DIR` | After comparing, copy `resultat.txt` and the `.md5` files to `DIR` and verify each copy with `cmp` |
| `--hjaelp`, `--hjælp`, `-h` | Print the help text and exit |

Prerequisites:

- `python3` (checked through the shared `lib/require_tools.sh`).
- Every `ROOT` must be mounted and contain at least one of `DashCam/`, `Dragic/` and `NetBackup/`.
- No root needed, as long as the user can read the files. The NAS shares are mounted with `uid=1000`, and the drives are readable by `nenad`.

### Configuration (top of script)

| Variable | Default | Meaning |
| --- | --- | --- |
| `ARBEJD` | `~/wd-1til1` | Work folder (overridden by `--arbejd`) |
| `TRAADE` | `4` | Threads per location (overridden by `--traade`) |
| `MAPPER` | `DashCam Dragic NetBackup` | Top folders hashed under each root |
| `UDELAD_MAPPER` | `#recycle @eaDir #snapshot lost+found` | Folders skipped, same as `WD_Backup.sh` |
| `UDELAD_FILER` | `.DS_Store Thumbs.db` | Files skipped, same as `WD_Backup.sh` |

---

## What the Script Does

### Step 1 – Check the input

Parses the options and the `NAME=ROOT` pairs, creates the work folder, and checks that every root exists and contains at least one of the three top folders. An unknown option prints the help text and exits `2`.

### Step 2 – Hash every location at the same time

Starts one Python process per location, all in parallel. Each process:

- Reads `NAME.tsv` if it already exists, so files hashed by an earlier run are skipped. An interrupted run continues where it stopped.
- Walks `DashCam/`, `Dragic/` and `NetBackup/` in sorted order, skipping the excluded folders and files and symbolic links.
- Hashes the files with `N` worker threads, reading 4 MiB at a time. Only the main thread writes, so lines are never mixed.
- Appends one line per file to `NAME.tsv`: `md5<TAB>bytes<TAB>path`, with the path relative to the root. Tabs, newlines and backslashes in names are escaped. A line is written only after the whole file has been read, so an interrupted file is never stored half-hashed.
- Every 200 files writes `NAME.tsv.status` (time, files, TB, MB/s, last file). At the end it writes `FÆRDIG …`.
- Writes unreadable files (`LÆS`), unreadable folders (`MAPPE`) and missing top folders (`MANGLER`) to `NAME.tsv.fejl`.

Follow progress with `watch -n 60 'cat ~/wd-1til1/*.tsv.status'`.

### Step 3 – Compare

Loads every `NAME.tsv` and compares the MD5 of each path across all locations. Every path that differs, or is missing in a location (shown as `-`), is written to `resultat.txt` as `AFVIGER<TAB>name=md5 …<TAB>path`. The file ends with the file count per location, the number of differences, `# RESULTAT: ALLE ENS` or `# RESULTAT: N AFVIGELSER`, and a timestamp.

### Step 4 – MD5 lists

Writes `NAME.md5` for every location in `md5sum` format (`md5  path`), sorted by path. The lists can be checked later from the root of a copy with `md5sum -c --quiet NAME.md5`.

### Step 5 – Optional copy (`--kopier`)

Copies `resultat.txt` and the `.md5` files to the given folder (for example on the NAS) and verifies each copy with `cmp`.

### Step 6 – Exit code

`0` if every location has identical files, `1` if there are differences or an error occurred, `2` for wrong usage.

---

## Notes

- **The NAS is the bottleneck.** The Synology (Marvell Armada-375, 2 cores, 0.5 GB RAM) delivers about 25–30 MB/s on small files and about 30 MB/s per SMB connection on large files, whatever the thread count. Samba serves each TCP connection with one process on one core. A second mount of the same share with `nosharesock` gives a second connection, and together they reached about 50 MB/s. A full NAS run (≈6.7 TB) takes about two days. The USB drives are much faster.
- **Avoid NAS maintenance while hashing.** The Antivirus Essential full scan and the weekly extended SMART test (both at 03:00) brought the NAS down to 3–12 MB/s on 27.12.2026. Pause or move them in DSM before a long run.
- **Restarting is cheap.** Stop the script with Ctrl-C and run the same command again. Only files not yet in `NAME.tsv` are hashed. Delete `NAME.tsv` to start a location from scratch.
- **Paths, not content, decide what is compared.** A file renamed on one side shows up as missing on one side and extra on the other.
- **Files that change during the run.** Log files that are still written on the NAS (e.g. `Dragic/Rap/GPS_log/…`) can differ from the backup copy. That is expected, not damage.
- **Language.** Console output, file content and comments are in Danish.
- **Machine-specific defaults.** `~/wd-1til1`, `/mnt`, `/mnt/backup` and `/media/veracrypt1` match `lap-debd-daily-lap`.
