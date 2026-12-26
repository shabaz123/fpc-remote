# FPC1000/FPC1500 Series Remote Viewer

A lightweight desktop and mobile remote front-panel viewer for the **Rohde & Schwarz FPC1000 / FPC1500** Series Spectrum Analyzer / Vector Network Analyzer, built with Flutter for **Windows** and **Android**.

Supports connecting over **Wi-Fi**, **Ethernet (LAN)**, **Direct Ethernet** (an Ethernet cable straight between a PC and the FPC), and **USB**.

![FPC Remote live spectrum view](screenshots/main_view.png)

## What Does It Do?

R&S offer *InstrumentView* for desktop use, and *MobileView* for Android/iPhone. The **FPC Remote** app in this repository is more lightweight and simpler, and doesn't need a VISA or USBTMC installation (it uses standard TCP sockets over your network or the FPC's USB virtual Ethernet interface). It only provides a subset of functionality that the R&S apps support, however.

### Supported Functionality

* **Remote view of the screen** — Live streaming of the instrument's 1366×768 display with automatic delta-frame updates and optional auto-reconnect.
* **Four ways to connect:**
  * **Wi-Fi** (shared wireless network)
  * **Ethernet (LAN)** (shared wired network via router/switch)
  * **Direct Ethernet** (single Ethernet cable directly between your Windows PC and the FPC, with a built-in temporary local DHCP server so no router or manual instrument static IP is needed)
  * **USB** (plug-and-play over the FPC's built-in USB virtual network interface at `172.16.10.10`)
* **Full physical & softkey control** — All physical front-panel buttons, rotary control, numeric/unit keypad, and soft-buttons are supported via a translucent popup controls panel that slides out from the left side when you tap or swipe the **`>`** handle overlaid on the left edge (or press **F2** on Windows). Softkeys on the right side of the instrument screen can also be clicked or tapped directly.
* **Resizable view** — Freely resize the window to place it in a convenient location on your desktop (preserving aspect ratio with dark letterboxing by default), or enable **Stretch to fill** to fill your phone or window.
* **Easy to read on a mobile phone** — Landscape-first layout with large, clear buttons and rotary controls on the popup overlay, plus adjustable overlay transparency (45%–100%):

  ![FPC Remote running on an Android mobile phone](screenshots/mobile_view.jpg)

* **Desktop keyboard & mouse-wheel shortcuts** — Control frequency, units, navigation, and the rotary knob directly from your PC keyboard and scroll wheel.
* **Text SCPI console** — Built-in line-oriented SCPI command and query console (`*IDN?`, etc.) over TCP port `5555`.

### Unsupported Functionality

* **No file management** — No ability to view or transfer files or access the instrument's file system in any way (note: the front-panel **Photo** button saves a screenshot locally on the instrument itself, e.g. to internal storage / USB, rather than transferring it to your PC or phone).
* **No local screenshot capture button** — Instead, use your operating system's existing Print Screen / Snipping Tool (`Win + Shift + S` on Windows), or the built-in screen snapshot feature on your mobile phone.
* **No binary SCPI transfers** — The SCPI console is for text commands and single-line text queries only (do not request binary trace or screenshot block transfers there).

---

## Usage

1. **Close other remote sessions:** Close *InstrumentView*, *MobileView*, or any other active remote-display sessions on the instrument (the FPC only serves one remote display session at a time).
2. **Install the app:** Go to the [Releases](https://github.com/shabaz123/fpc-remote/releases) page to download the **Windows x64 installer** (`FPC_Remote_Setup_0.5.0_x64.exe`) or the **Android APK** (`fpc-remote.apk`), and install it on your device.
3. **Select your connection mode in Settings:** Launch **FPC Remote**, click **Settings**, choose your connection profile (**USB**, **LAN / Wi-Fi**, or **Direct Ethernet**), configure your display scaling preference, and click **Save**. Each connection profile remembers its settings independently.

   ![Settings screen](screenshots/settings.png)

4. **Connect:** Click the **`✓`** (**Connect**) button on the welcome screen (or inside the Controls panel) to connect using your saved profile.

### Connection Modes

* **LAN / Wi-Fi:** Connect both your PC/phone and the FPC to the same network or Wi-Fi access point. Enter the instrument's IP address or hostname in **Settings → LAN / Wi-Fi**, save, and connect.
* **USB:** Connect a USB cable from the FPC's USB device port to your PC (or supported Android device with USB OTG Ethernet support). Once the operating system enumerates the FPC's USB virtual Ethernet adapter, select **Settings → USB** (which automatically uses the fixed R&S USB address `172.16.10.10`), save, and connect—no VISA drivers needed.
* **Direct Ethernet (cable directly between PC and FPC):**
  * **Windows with built-in Local DHCP (recommended):** Leave DHCP **ON** in the FPC's network settings and plug an Ethernet cable directly between the FPC and a dedicated Ethernet port/USB-Ethernet adapter on your PC (do **not** connect that adapter to a shared network).
    1. In **Settings → Direct Ethernet**, turn on **Enable local DHCP server** and select your dedicated physical Ethernet adapter from the list.
    2. Click **Configure adapter (administrator)** once and approve the Windows UAC prompt to set the dedicated adapter to `192.168.50.1/24` (with no gateway; adapters that already have a default gateway or conflicting `192.168.50.0/24` subnet are refused for safety). You can return the adapter to normal automatic Windows DHCP at any time via **Restore automatic IPv4 (administrator)**.
    3. Tick the dedicated-cable confirmation checkbox and click **Save**, then click **`✓`** (**Connect**).
    4. On Connect, approve the UAC prompt for a temporary, session-scoped inbound UDP 67/68 Windows Firewall rule on that interface. The app leases `192.168.50.2` to the FPC and connects automatically (if the FPC was already waiting for DHCP, unplug/replug the cable once to trigger an immediate lease). When you click **Disconnect** or close the app, the DHCP helper stops and the temporary firewall rule is automatically removed.
  * **Manual Static IP (Windows or Android):** Leave **Enable local DHCP server** off, configure static IPs on the same subnet on both your device and the FPC, and enter the FPC's IP in **Settings → Direct Ethernet**.

---

### Using the Controls Overlay

Tap or swipe right on the translucent **`>`** handle on the left side of the display (or press **F2** on Windows) to open the **Controls** overlay:

![Controls overlay header and function keys](screenshots/controls_top.png)

* **Overlay opacity:** Drag the slider (`45%` to `100%`) to see the trace behind the panel while operating controls. Your preference is saved automatically.
* **Settings & SCPI:** Open **Settings** (gear icon) to switch connection profiles or display options, or click **SCPI** to send text SCPI commands/queries. Hover or long-press the connection status line to view full diagnostic details if an error occurs.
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
powershell -ExecutionPolicy Bypass -File .\network\test_dhcp.ps1
powershell -ExecutionPolicy Bypass -File .\network\test_firewall_session.ps1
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
