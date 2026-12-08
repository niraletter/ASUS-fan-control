# ASUS Fan Control

A bar widget for ASUS laptops on Linux to monitor fan speed and temperatures, switch thermal profiles, and set manual fan speeds directly through the Embedded Controller (EC).

![ASUS Fan Control Preview](<img width="763" height="680" alt="preview" src="https://github.com/user-attachments/assets/fe3a3491-6f4e-4581-8a3c-d6957972852a" />
)

## Features

- **Adaptive bar icon:** Shows a Nerd Font fan icon that changes based on your active speed tier (Auto, 0%, 1-20%, 21-40%, 41-60%, 61-80%, 81-100%). Polling pauses automatically when the popup is closed.
- **Simple hover tooltip:** Displays live fan RPM and CPU temperature.
- **Live sensor readings:** Tracks CPU fan RPM, CPU package temperature, and NVMe temperature by sensor name so reboots never break it.
- **Thermal profiles:** Switch between Quiet, Balanced, and Performance using `asusctl`.
- **Direct EC fan speed:** Includes quick presets (Auto, 20%, 40%, 60%, 80%, Max) and a 0-100% slider in 5% steps. Right-click the slider track to return to Auto. Supports [asus-fan-control-ec](https://github.com/Keyitdev/asus-fan-control-ec) and [nbfc-linux](https://github.com/nbfc-linux/nbfc-linux).

## Install

```bash
omarchy plugin add https://github.com/niraletter/ASUS-fan-control.git --enable
```

## Update

```bash
omarchy plugin update niraletter.fan-control
```

## Remove

```bash
omarchy plugin remove niraletter.fan-control
```

## Direct EC Fan Control Setup (Optional)

Some ASUS laptops do not expose standard Linux PWM fan controls in the BIOS. You can enable manual 0-100% fan speed using [asus-fan-control-ec](https://github.com/Keyitdev/asus-fan-control-ec):

1. Build and run the read-only `fan-info` check first:

   ```bash
   git clone https://github.com/Keyitdev/asus-fan-control-ec.git
   cd asus-fan-control-ec
   make
   sudo ./asus-fan-control-ec fan-info
   ```

   Check that `Fan count` and `Fan speed reg` match your live fan speed. On Intel ASUS laptops, the AMD MMIO line may show `65535 rpm`, while the I/O port registers still work normally.

2. Install the binary and allow passwordless access for users in the `wheel` group:

   ```bash
   sudo make install
   printf '%%wheel ALL=(root) NOPASSWD: /usr/local/bin/asus-fan-control-ec\n' | sudo tee /etc/sudoers.d/asus-fan-control-ec
   sudo chmod 0440 /etc/sudoers.d/asus-fan-control-ec
   sudo visudo -cf /etc/sudoers.d/asus-fan-control-ec
   ```

If `nbfc_service` from `nbfc-linux` is running instead, the plugin detects and uses it automatically.

## Keep Thermal Profiles Separate from Power Profiles (Optional)

By default, `power-profiles-daemon` watches `/sys/firmware/acpi/platform_profile` and syncs your system power profile whenever ASUS changes its thermal profile. To keep them independent:

1. Block `platform_profile` in `power-profiles-daemon`:

   ```bash
   sudo mkdir -p /etc/systemd/system/power-profiles-daemon.service.d
   printf '[Service]\nExecStart=\nExecStart=/usr/lib/power-profiles-daemon --block-driver=platform_profile\n' \
     | sudo tee /etc/systemd/system/power-profiles-daemon.service.d/block-platform-profile.conf
   sudo systemctl daemon-reload
   sudo systemctl restart power-profiles-daemon
   ```

2. Stop `asusd` from changing CPU energy preference when switching thermal profiles:

   ```bash
   sudo systemctl stop asusd
   sudo sed -i 's/platform_profile_linked_epp: true,/platform_profile_linked_epp: false,/' /etc/asusd/asusd.ron
   sudo systemctl start asusd
   ```

## Tested Hardware

- **ASUS Zenbook UX3404VA / Q410VA** (13th-gen Intel, `asus-nb-wmi`, `asusd` 6.5.0, `asus-fan-control-ec`)

## License

Released under the [MIT License](LICENSE).
