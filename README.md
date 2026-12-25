# FPC1000/FPC1500 Series Remote Viewer

A lightweight desktop and mobile remote front-panel viewer for the **Rohde & Schwarz FPC1000 / FPC1500** Series Spectrum Analyzer / Vector Network Analyzer, built with Flutter for **Windows** and **Android**.

![FPC Remote live spectrum view](screenshots/main_view.png)

## What Does It Do?

R&S offer *InstrumentView* for desktop use, and *MobileView* for Android/iPhone. The **FPC Remote** app in this repository is more lightweight and simpler, and doesn't need a VISA installation (it uses standard TCP sockets directly over your LAN). It only provides a subset of functionality that the R&S apps support, however.

### Supported Functionality

* **Remote view of the screen** — Live streaming of the instrument's 1366×768 display over LAN with automatic delta-frame updates and optional auto-reconnect.
* **Full physical & softkey control** — All physical front-panel buttons, rotary control, numeric/unit keypad, and soft-buttons are supported via a translucent popup controls panel that slides out from the left side when you tap or swipe the **`>`** handle overlaid on the left edge (or press **F2** on Windows). Softkeys on the right side of the instrument screen can also be clicked or tapped directly.
* **Resizable view** — Freely resize the window to place it in a convenient location on your desktop (preserving aspect ratio with dark letterboxing by default), or enable **Stretch to fill** to fill your phone or window.
* **Easy to read on a mobile phone** — Landscape-first layout with large, clear buttons on the popup controls overlay and adjustable overlay transparency (45%–100%).
* **Desktop keyboard & mouse-wheel shortcuts** — Control frequency, units, navigation, and the rotary knob directly from your PC keyboard and scroll wheel.
* **Text SCPI console** — Built-in line-oriented SCPI command and query console (`*IDN?`, etc.) over TCP port `5555`.

### Unsupported Functionality

* **No file management** — No ability to view or transfer files or access the instrument's file system in any way (note: the front-panel **Photo** button saves a screenshot locally on the instrument itself, e.g. to internal storage / USB, rather than transferring it to your PC or phone).
* **No local screenshot capture button** — Instead, use your operating system's existing Print Screen / Snipping Tool (`Win + Shift + S` on Windows), or the built-in screen snapshot feature on your mobile phone.
* **No binary SCPI transfers** — The SCPI console is for text commands and single-line text queries only (do not request binary trace or screenshot block transfers there).

---

## Usage

1. **Prepare the instrument:** Ensure your FPC1000/FPC1500 is connected to the same reachable LAN/Wi-Fi network as your Windows PC or Android device, and close *InstrumentView*, *MobileView*, or any other active remote-display sessions (the instrument only serves one remote display session at a time).
2. **Install the app:** Go to the [Releases](https://github.com/shabaz123/fpc-remote/releases) page to download the **Windows x64 installer** (`.exe`) or the **Android APK** (`.apk`), and install it on your device.
3. **Configure the IP address:** Launch **FPC Remote**, click **Settings**, enter the IP address or hostname of your FPC instrument, choose your preferred display scaling, and click **Save**.

   ![Settings screen](screenshots/settings.png)

4. **Connect:** Click **Connect** on the welcome screen (or inside the Controls panel). Once connected, the live instrument display appears immediately.

### Using the Controls Overlay

Tap or swipe right on the translucent **`>`** handle on the left side of the display (or press **F2** on Windows) to open the **Controls** overlay:

![Controls overlay header and function keys](screenshots/controls_top.png)

* **Overlay opacity:** Drag the slider (`45%` to `100%`) to see the trace behind the panel while operating controls. Your preference is saved automatically.
* **Settings & SCPI:** Open **Settings** (gear icon) to change the instrument IP or display options, or click **SCPI** to send text SCPI commands/queries.
* **Instrument function keys:** Access `Freq`, `Span`, `Ampt`, `BW`, `Sweep`, `Trace`, `Marker`, `Mkr>`, `Meas`, `Mode`, `Setup`, `Lines`, `Photo`, `SaveRecall`, and `Preset` (pressing **Preset** asks for confirmation first so you don't reset a measurement accidentally).

Scroll down in the Controls panel for the rotary encoder, directional pad, numeric/unit keypad, and `S1`–`S8` softkey shortcuts:

![Rotary encoder, cursor cluster, and numeric keypad](screenshots/controls_overlay.png)

* **Direct softkeys:** You can click or tap the instrument's right-hand softkey column directly on the live display—even while the Controls panel is open—or use the `S1`–`S8` buttons at the bottom of the panel.
* **Dismissing the overlay:** Tap anywhere on the spectrum plot area or dark border, click the **`X`** button, or press **F2** (or **Esc** when disconnected).

### Windows Keyboard & Mouse Shortcuts

When viewing the instrument on Windows, you can use your keyboard and mouse directly:

| Input | Instrument Action |
| :--- | :--- |
| **F2** | Open / close the Controls overlay |
| **Mouse Wheel** or **Page Up / Page Down** | Rotate rotary knob (`CW` / `CCW`) |
| **Arrow Keys** (`↑` `↓` `←` `→`) | Directional cursor keys |
| **Enter** / **Numpad Enter** | Confirm / Enter |
| **Esc** | Escape / Cancel |
| **Backspace** | Backspace |
| **`0`–`9`**, **`.`**, **`-`** | Numeric entry, decimal point, and `+/-` |
| **`G`** / **`M`** | `GHz` / `MHz` unit termination |

---

## Building from Source

If you want to modify or build the app yourself, install the **Flutter SDK** (`>=3.6.0`), plus **Visual Studio with "Desktop development with C++"** (for Windows builds) and/or **Android SDK tools** (for Android builds). No VISA libraries or third-party native drivers are needed.

```powershell
flutter pub get
flutter analyze
flutter test
```

*(If creating platform runner folders from scratch on a clean checkout without `android/` or `windows/`, run `powershell -ExecutionPolicy Bypass -File .\setup.ps1`.)*

### Build Release Binaries

* **Windows (x64 executable & bundle):**
  ```powershell
  flutter build windows --release
  ```
  The release directory is generated at `build\windows\x64\runner\Release\`.

* **Windows Installer (Inno Setup 6):**
  If [Inno Setup 6](https://jrsoftware.org/isinfo.php) is installed, build a standalone installer (`build\installer\FPC_Remote_Setup_<version>_x64.exe`) with:
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\build_installer.ps1
  ```

* **Android Release APK:**
  ```powershell
  flutter build apk --release
  ```
  The APK is output to `build\app\outputs\flutter-apk\app-release.apk`.

---

## Protocol Overview

FPC Remote communicates with the instrument over two standard TCP sockets:

* **TCP `5555` (Raw SCPI):** Queries `*IDN?`, activates remote display streaming via `SYSTem:REMote:DISPlay 6666`, verifies `SYST:ERR:CODE?`, and handles interactive text commands from the SCPI console.
* **TCP `6666` (Framebuffer & Input Stream):**
  * Reads the 304-byte identification header (`0mmj` magic, width, height, color depth).
  * Decodes run-length encoded (RLE) 32-bit BGRA full frames (message type `0`) and scanline delta updates (message type `3`) in pure Dart without intermediate disk or image-file round trips.
  * Sends front-panel key presses (`0x8000` + 16-bit little-endian key code) and optional experimental pointer coordinates (`0x0004` + normalized `X`, `Y`).
