# Convert Script

Renames every file (and directory) in the current folder to uppercase, converts any resulting `.HEIC` files to quality-100 JPEGs with `heif-convert`, then runs a second uppercase-rename pass with the `rename` utility. It is a general "normalize this folder and convert HEIC" utility, not restricted to photo files for the rename steps.

---

## Usage

```console
chmod +x Convert.sh
bash Convert.sh
```

Run it from inside the folder you want to convert. The script takes no arguments — it always operates on every entry of the current working directory.

Prerequisites:

- `heif-convert` (from a libheif tools/examples package) must be installed.
- The `rename` utility (Perl-style `rename 'y/a-z/A-Z/' *`) must be installed.
- Standard `tr`/`mv` (present on any Linux system).
- Dependency check: the script starts by sourcing the shared `lib/require_tools.sh` (found by walking up from the script's own folder) and stops with an `apt install` hint if any of these are missing: `heif-convert`, `rename`

---

## What the Script Does

### Step 1 – Uppercase every entry in the folder

Loops over `*` and uses `mv -nT -- "$f" "$new_name"` (with `new_name` built by `tr 'a-z' 'A-Z'`) to rename **every** file and directory in the current working directory to its uppercase form — not limited to images. Names that are already uppercase are skipped silently. If the uppercase name already exists, the entry is left alone and a `Skipped: ...` message is printed to stderr.

### Step 2 – Convert HEIC to JPEG

`for f in *.HEIC` now matches because Step 1 already uppercased extensions. Each matched file is converted with `heif-convert -q 100 "./$f" "./${f%.HEIC}.JPG"`, producing a quality-100 JPEG with the same base name. If that `.JPG` already exists, the conversion is skipped with a message on stderr, and if there are no `.HEIC` files the loop does nothing. The original `.HEIC` file is **not** deleted.

### Step 3 – Uppercase pass again

`rename 'y/a-z/A-Z/' ./*` re-applies an uppercase transliteration to everything in the folder. Since names are already uppercase after Step 1, it normally changes nothing. For entries skipped in Step 1 it prints a `not renamed: ... already exists` message.

---

## Notes

- **Unfiltered:** Steps 1 and 3 rename every file and subdirectory in the working directory to uppercase, unconditionally — there is no filter for image files and no dry run.
- **Nothing is overwritten:** if two names collide when uppercased (e.g. `img1.jpg` and `IMG1.JPG`), the lowercase one keeps its name and is reported as skipped.
- Running this in a directory that also contains unrelated files or subfolders will rename those too.
- The source `.HEIC` is kept after conversion (unlike `Sort_Total.sh`'s optional DNG deletion), so both the `.HEIC` and the new `.JPG` remain afterward.
- **The script ignores any argument passed to it.** `Update_PVT_Folders.sh` calls it as `"$CONVERT_SCRIPT" "$file"`, but `Convert.sh` never references `$1`/`$@` — it always processes every entry of whatever directory is current when it runs, regardless of what filename was passed in.
- Re-running is safe: already-uppercase names are unaffected, and a `.HEIC` whose `.JPG` already exists is not converted again. To force a new conversion, delete or move the `.JPG` first.
- A `.JPG` that merely shares a base name with a `.HEIC` (e.g. another shot with the same number) also blocks the conversion. Check the `Skipped:` messages.
- Missing tools are caught up front: if `heif-convert` or `rename` are not installed, the dependency check stops the script before anything is renamed.
- Comments are in English.
