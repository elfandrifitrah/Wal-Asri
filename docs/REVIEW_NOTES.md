# App Store Review Notes — Wal-Asri

## How to Test Wal-Asri
1. Wal-Asri runs as a lightweight floating desktop pill with a Menu Bar icon and Dock icon (Dock icon can be toggled in Settings → Advanced).
2. On first launch, a 3-step onboarding window appears:
   - **Step 1 (Location):** Click **Use my location** to test macOS CoreLocation, or type any city (e.g., "Jakarta", "London", "Tokyo") to test MapKit search without granting location permission.
   - **Step 2 (Alerts):** Choose **Chime** or **Silent glow** and optionally allow macOS notifications.
   - **Step 3 (Quick Tour):** Click **Start using Wal-Asri**. Note that "Open Wal-Asri when my Mac starts" is **unchecked by default** (opt-in only).
3. **Floating Pill:** Shows the next prayer clock time on the left, Focus ring + Play/Pause button on the right, and a Mute bell button.
   - Click anywhere on the pill to open the **Expanded Card** (daily prayer schedule + Focus controls).
   - Drag the pill to move it anywhere on screen; right-click for quick actions (Size, Pin mode, Settings, Quit).
   - If the pill is hidden to the menu bar, click the **crescent/sun icon** in the macOS menu bar to show it again or quit the app.
4. **Permissions Denied Gracefully:**
   - Denying Location works seamlessly via manual city search or built-in offline cities.
   - Denying Notifications still allows in-app floating prayer cards, chime playback, and visual glow.
5. **No Account Required:** All features work locally with no login or external server.
