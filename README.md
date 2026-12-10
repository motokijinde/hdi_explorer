English | [日本語](README.ja.md)

# HDI Explorer

An app for browsing disk images from NEC's PC-9800 series (PC-9801, PC-9821, etc.) like the Mac Finder, and for copying files in and out of them.
You can add, extract, and delete files without starting an emulator (such as Neko Project II).

- Supports hard disk and floppy disk images
- Copy files in and out with drag and drop
- Even a blank image just created with np2's "NewDisk" can be formatted on the spot
- The app is shown in English or Japanese, following your Mac's language setting

![Dragging files from the Finder into a disk image](docs/images/hdi_drag.gif)

> [!NOTE]
> This English README was translated from the [Japanese README](README.ja.md) with the help of AI. If anything is unclear or wrong, please let us know in Issues.

| Item | Details |
|---|---|
| Version | 0.5 |
| License | [MIT License](LICENSE) |
| Supported OS | macOS 14 (Sonoma) or later |
| Supported CPU | Apple Silicon (M1 or later), Intel |

## Contents

- [Requirements](#requirements)
- [Supported disk images](#supported-disk-images)
- [Download and install](#download-and-install)
- [Building from source](#building-from-source)
- [Usage](#usage)
  - [Opening a disk image](#opening-a-disk-image)
  - [The window](#the-window)
  - [Moving between folders](#moving-between-folders)
  - [Switching partitions](#switching-partitions)
  - [Adding files](#adding-files)
  - [Extracting (exporting) files](#extracting-exporting-files)
  - [Copying between disk images](#copying-between-disk-images)
  - [Creating a new folder](#creating-a-new-folder)
  - [Renaming](#renaming)
  - [Deleting](#deleting)
  - [Changing attributes](#changing-attributes)
  - [Formatting an unformatted disk](#formatting-an-unformatted-disk)
- [File name rules](#file-name-rules)
- [Cautions](#cautions)
- [Troubleshooting](#troubleshooting)
- [For developers](#for-developers)
- [Release notes](#release-notes)
- [License](#license)

## Requirements

- macOS 14 (Sonoma) or later
- A universal app that runs on both Apple Silicon (M1 or later) and Intel Macs
- Tested on Apple Silicon Macs. Not tested on Intel Macs
- Building from source requires Swift 5.9 or later (Xcode or the Command Line Tools)

## Supported disk images

| Type | Extensions | Details |
|---|---|---|
| HDI | `.hdi` | Hard disk (Anex86 format; used for SASI/IDE in np2) |
| NHD | `.nhd` | Hard disk (T98-Next format) |
| D88 | `.d88` `.d98` `.88d` `.98d` | Floppy disk |
| HDM | `.hdm` | Floppy disk (raw 2HD image) |
| FDI | `.fdi` | Floppy disk (Anex86 format) |

It can read and write disks formatted by MS-DOS with FAT12/FAT16.

- Hard disks with both 256-byte (SASI) and 512-byte sectors are supported
- If a hard disk has more than one MS-DOS partition, you can switch between them
- FAT32 disks and non-MS-DOS disks (such as game-specific formats) cannot be opened

## Download and install

1. Download the latest `HDIExplorer-<version>.zip` from [Releases](../../releases) on GitHub
2. Open the zip to get `HDIExplorer.app`, and move it to the `Applications` folder
3. Double-click `HDIExplorer.app` to start it

### First launch

The released app is notarized by Apple, so you can open it with a double-click.
The first time you open it, macOS may ask whether to open an app downloaded from the internet; click "Open".

Apps from 0.3 and earlier aren't notarized, so macOS will say they can't be opened. Please use the latest version.

## Building from source

In Terminal, go to the `HDIExplorer` folder and run `build.sh`.

```bash
cd HDIExplorer
```

```bash
./build.sh
```

When the build finishes, you get `build/HDIExplorer.app`.
You can run it as is, but copying it to the `Applications` folder is handy.

`build.sh` does the following:

1. Builds release versions for Apple Silicon and Intel, and combines them into one universal binary
2. Adds the app icon, `Info.plist`, and the Japanese and English language files (`Localization`), and packages everything as a `.app`
3. Signs it so it can run on your own Mac (ad-hoc signing)

When making a zip for distribution, use `ditto` so the Finder information is kept.

```bash
ditto -c -k --keepParent build/HDIExplorer.app build/HDIExplorer-0.5.zip
```

You can rebuild while the app is running. The new version is used after you restart the app.

## Usage

### Opening a disk image

You can open one in any of these ways:

- When the app starts, an Open panel appears; choose a disk image
- "File" → "Open…" in the menu (⌘O)
- The "Open" button in the toolbar
- In the Finder, drag a disk image onto the HDI Explorer icon
- In the Finder, right-click a disk image and choose HDI Explorer from "Open With"

Each disk image opens in its own window. You can open several images at the same time.
Recently opened images can be opened again from "File" → "Open Recent".

### The window

![The HDI Explorer window](docs/images/hdi_window.png)

The top of the window shows:

- **Left**: the current location (for example, `A:\GAMES\SAVE`)
- **Tag icon**: the volume label (only if one is set)
- **Right**: free space

The columns of the file list are:

| Column | Details |
|---|---|
| Name | The file name. Folders have a folder icon |
| Attributes | Attributes in the order `R` (read-only), `H` (hidden), `S` (system), `A` (archive). Attributes that are not set are shown as `-` (for example, `R-S-`) |
| Size | File size (bytes) |
| Modified | Date and time the file was last modified |

Hidden and system files (`IO.SYS`, `MSDOS.SYS`, etc.) are shown in a lighter color.
Folders come first in the list, followed by files sorted by name.

### Moving between folders

- **Double-click** a folder to go into it
- Use the **"Up"** button in the toolbar to go back to the parent folder (disabled at the top level)

### Switching partitions

If a hard disk has two or more MS-DOS partitions, a "Partition" menu appears in the toolbar.
Choose a partition there to switch to its contents. Right after opening, the first partition is shown.

### Adding files

Adds files and folders from the Mac to **the folder you are currently viewing** in the disk image.

- Drag and drop files or folders from the Finder onto the window
- Click the "Add" button in the toolbar and choose files or folders (you can choose more than one)
- Right-click an empty area of the file list and choose "Add…"

When you add a folder, the files and folders inside it are added too.

- Mac hidden files (names starting with `.`, such as `.DS_Store`) are not added
- The modification date and time of the Mac file is used as is
- If adding even one item inside a folder fails, adding that whole folder is canceled (it is never left half-added)

#### When an item with the same name already exists

| Situation | What happens |
|---|---|
| A file with the same name exists | Asks whether to overwrite it |
| The file to be overwritten is read-only or a system file | Shows an extra warning asking "Do you really want to overwrite it?" |
| A folder with the same name exists (when adding a folder) | Asks whether to add the contents into it. Files with the same name inside are overwritten, but read-only and system files are not; they are listed afterward |
| A file and a folder have the same name | Cannot be added, so an error is shown |

### Extracting (exporting) files

Copies files and folders from the disk image to the Mac.

- Select files or folders and drag and drop them onto the Finder or the desktop
- Select them, click the "Export" button in the toolbar, and choose a destination folder
- Select them, right-click, and choose "Export…"

When you export a folder, its contents are exported too.

- The date and time stored in the disk image are used as is
- MS-DOS attributes (read-only, hidden, etc.) are quietly recorded on the exported files. If you add those files with HDI Explorer again, the attributes are restored
- When you use the "Export" button and an item with the same name already exists at the destination, it is skipped instead of overwritten (you are told about it afterward)

### Copying between disk images

Open two disk images and drag files from one window to the other to copy them directly.
This is handy, for example, for moving game files from a floppy to a hard disk.

### Creating a new folder

- Click the "New Folder" button in the toolbar
- Right-click an empty area of the file list and choose "New Folder…"

Enter a name and click "Create" to create it inside the current folder.
The name must follow the [file name rules](#file-name-rules).

### Renaming

Select one file or folder, right-click, and choose "Rename…".
A field with the current name appears. Edit it and click "Rename".

- Like the MS-DOS `REN` command, only the name changes. The modification date, attributes, and contents stay the same
- The name must follow the [file name rules](#file-name-rules). You cannot rename an item to the name of a file or folder that already exists
- If you try to rename a read-only or system file, a warning is shown. Renaming `IO.SYS`, `MSDOS.SYS`, etc. may make MS-DOS unable to boot

### Deleting

Select files or folders and click the "Delete" button in the toolbar, or right-click and choose "Delete…".
Before deleting, a list of the items to be deleted is shown for confirmation.

- Deleting a folder also deletes its contents
- If the items include read-only or system files, a list of those files and a warning are shown. Deleting `IO.SYS`, `MSDOS.SYS`, etc. may make MS-DOS unable to boot
- **Deleting cannot be undone.** Items do not go to the Mac Trash

### Changing attributes

Select files or folders, right-click, and choose "Attributes…". Like the MS-DOS `ATTRIB` command, you can change these four:

- Read-only (R)
- Hidden (H)
- System (S)
- Archive (A)

You can also select several items and change them at once.
An attribute whose value differs between items is shown as "－" (mixed). If you leave it as is, that attribute keeps its current value on each item.

### Formatting an unformatted disk

When you open a disk image just created with np2's "NewDisk", the app asks whether to format it.
Click "Format" to format it as an MS-DOS data disk and open it.

| Type | How it is formatted |
|---|---|
| D88 floppy | 2DD (640KB), 2HD (1.25MB), or 1.44MB, matching the type chosen when it was created in np2. The disk name and write-protect setting are kept |
| Hard disk (HDI, NHD) | The whole disk becomes one MS-DOS partition. FAT12 or FAT16 is chosen the same way the real MS-DOS FORMAT does |

- The formatted disk is a **data disk**. You cannot boot MS-DOS from it. To make a boot disk, use `FORMAT /S` inside the emulator
- Hard disks larger than 64MB can only be read by MS-DOS 5.0 or later. A warning is also shown when formatting
- Hard disks of 64MB or less, and hard disks with 256-byte sectors (SASI), are formatted so that MS-DOS 3.3 can also read them
- Click "Cancel" to stop opening without changing anything
- HDM, FDI, and unformatted images not created with np2 cannot be formatted. Format them inside the emulator before opening them

## File name rules

File and folder names in a disk image must follow MS-DOS rules.

- Names are up to 8 bytes, and extensions up to 3 bytes (the so-called "8.3 format")
- Full-width characters (those that can be written in Shift JIS) can also be used. Each full-width character counts as 2 bytes
- Half-width letters are converted to uppercase automatically
- These characters cannot be used: space `"` `*` `+` `,` `.` `/` `:` `;` `<` `=` `>` `?` `[` `\` `]` `|` (only one `.` can be used, to separate the extension)

Files whose names do not follow these rules cannot be added, and an error is shown.
To add a file with a long name, shorten the name on the Mac first.

## Cautions

- **Changes are saved to the disk image immediately.** Every time you add, delete, or change attributes, the file is written right away. There is no "Save" step, and changes cannot be undone
- **Back up important disk images before working on them**
- Changing a disk image while an emulator is using it is not recommended. Quit the emulator or eject the image from that drive first. If both change it at the same time, one side's changes may be lost or the disk contents may be corrupted
- Deleting or overwriting system files (`IO.SYS`, `MSDOS.SYS`, `COMMAND.COM`, etc.) may make MS-DOS unable to boot from that disk

## Troubleshooting

| Message shown | Cause and solution |
|---|---|
| Not an MS-DOS disk | The disk is not formatted by MS-DOS, or it uses a game-specific format. Only MS-DOS disks can be opened. If it is unformatted, run FORMAT inside the emulator |
| No MS-DOS partition found | The hard disk has no MS-DOS partition. Create a partition and format it inside the emulator |
| FAT32 is not supported | FAT32 disks cannot be used |
| "..." cannot be made into an MS-DOS file name (8 characters + 3-character extension) | The name is too long or contains characters that cannot be used. See the [file name rules](#file-name-rules) and rename it |
| Not enough free space on the disk | The disk is full. Delete files you do not need, or use a larger disk |
| No more files can be added to this folder | The limit on the number of entries in the root folder has been reached. Create a folder and put the files in it |
| Cannot be read as an MS-DOS disk because the sector sizes are not uniform | This is a D88 with a special layout, for example for copy protection. HDI Explorer cannot handle it |

## For developers

### Folder layout

```
HDIExplorer/
├── README.md               This document (English)
├── README.ja.md            This document (Japanese)
├── LICENSE                 License (MIT)
├── Package.swift           Swift Package settings
├── build.sh                Script that builds the .app
├── Info.plist              App information (supported extensions, etc.)
├── Localization/           Tells macOS the app supports English and Japanese (names of document types in Japanese)
├── Icon/
│   ├── AppIcon.icns        App icon
│   └── make_icon.swift     Script that makes the icon
└── Sources/
    ├── HDIKit/             Reads and writes disk images (independent of the UI)
    │   ├── Localization.swift  Chooses English or Japanese for the text shown on screen
    │   ├── DiskImage.swift     Loading and saving images, detecting partitions
    │   ├── FATVolume.swift     FAT12/FAT16 file operations
    │   ├── FloppyFormat.swift  Formatting floppies
    │   └── HDDFormat.swift     Formatting hard disks
    ├── HDIExplorer/        The app's UI and operations
    │   ├── App.swift           Startup and menus
    │   ├── DiskDocument.swift  The document for one disk image
    │   ├── ContentView.swift   The window's UI
    │   └── ExplorerModel.swift Operations such as add, export, and delete
    └── hdikit-selftest/    Program for testing HDIKit
```

### Test program

`hdikit-selftest` lets you check HDIKit's reading and writing.
**The files you pass to it are modified, so always pass copies.**

```bash
swift run hdikit-selftest <copy of an HDI>
```

To check formatting, run it as follows. It compares the result with images formatted by the real MS-DOS to make sure they have the same layout.

```bash
swift run hdikit-selftest --format <work folder> <real 2HD D88> <real HDI with 512-byte sectors> <blank NHD made with np2> [<HDI with 256-byte sectors formatted by MS-DOS 3.3> <blank HDI with 256-byte sectors made with np2>]
```

## Release notes

### 0.5

- You can now rename files and folders (right-click and choose "Rename…")
- Changed the app identifier (bundle ID) to `io.github.motokijinde.hdiexplorer`. Display settings from earlier versions, such as the window position, are not carried over

### 0.4

- The released app is now notarized by Apple, so macOS no longer says it can't be opened the first time. The app works the same as 0.3

### 0.3

- The app now shows its text in Japanese or English, following the Mac's language setting
- Fixed the reason not being shown when a disk image could not be opened (for example, "The disk image format is not valid (Cannot read the HDI header)")
- Split the README into English (README.md) and Japanese (README.ja.md)

### 0.2

- First public release

## License

© 2026 JINDE

HDI Explorer is released under the [MIT License](LICENSE).
You may use, modify, and redistribute it freely, for personal or commercial use. When redistributing, include the copyright notice and the full license text.

This software comes with no warranty. The author is not responsible for any damage caused by its use (including corrupted disk images). Always back up important disk images before use.

The PC-9800 series (PC-9801, PC-9821, etc.) are personal computers made by NEC Corporation. HDI Explorer is personal software and is not affiliated with NEC.
