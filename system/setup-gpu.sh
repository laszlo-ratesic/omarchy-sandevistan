#!/bin/bash
# SANDEVISTAN / STEALTH: one-time setup for hybrid-graphics dGPU power management.
# Run as root; `sdvctl setup-gpu` shows this file and runs it with sudo.
#
# Writes plain config files, no services:
#   /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules
#       Puts the discrete GPU (the display controller that did NOT drive the boot
#       display) under runtime power management at boot, and lets the wheel group
#       write its power/control attribute, so modes can choose "on" (held awake)
#       or "auto" (may suspend when idle) without a password prompt each time.
#       Scope: that one sysfs attribute of that one device.
#   /etc/modprobe.d/sandevistan-nvidia-rtd3.conf   (NVIDIA only)
#       NVreg_DynamicPowerManagement=0x02: fine-grained runtime D3. Some laptops
#       report "Runtime D3 status: Disabled by default" without it. Boot images
#       are rebuilt because Omarchy loads nvidia from the initramfs.
# Refuses on machines with a single GPU: the GPU driving the screens is never managed.
# Undo: sdvctl remove-gpu.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

displays=() dgpus=()
for dev in /sys/bus/pci/devices/*; do
  [[ $(<"$dev/class") == 0x03* ]] || continue
  displays+=("$dev")
  [[ -e $dev/boot_vga && $(<"$dev/boot_vga") == 1 ]] || dgpus+=("$dev")
done
if (( ${#displays[@]} < 2 || ${#dgpus[@]} != 1 )); then
  echo "No hybrid-graphics discrete GPU found (${#displays[@]} display controller(s)); nothing to do." >&2
  exit 1
fi
dgpu=${dgpus[0]}
vendor=$(<"$dgpu/vendor")
case $vendor in
  0x10de | 0x1002) ;;
  *) echo "Unsupported dGPU vendor $vendor; nothing to do." >&2; exit 1 ;;
esac
echo "dGPU: ${dgpu##*/} (vendor $vendor)"

cat > /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules <<RULES
# SANDEVISTAN / STEALTH: hybrid-graphics dGPU runtime power management (sdvctl doctor).
# Runtime PM by default; the wheel group may switch power/control between on and auto.
ACTION=="add|bind", SUBSYSTEM=="pci", ATTR{vendor}=="$vendor", ATTR{class}=="0x03[0-9]*", ATTR{boot_vga}=="0", TEST=="power/control", ATTR{power/control}="auto", RUN+="/usr/bin/chgrp wheel /sys%p/power/control", RUN+="/usr/bin/chmod 0664 /sys%p/power/control"
RULES
if [[ $vendor == 0x10de ]]; then
  # The dGPU's HDMI audio function would otherwise keep it awake.
  echo 'ACTION=="add|bind", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x040300", TEST=="power/control", ATTR{power/control}="auto"' \
    >> /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules
fi
chmod 0644 /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules
udevadm control --reload

# Apply the permission now, so switches work before the reboot.
chgrp wheel "$dgpu/power/control"
chmod 0664 "$dgpu/power/control"

if [[ $vendor == 0x10de ]]; then
  printf '%s\n' "# SANDEVISTAN / STEALTH: fine-grained runtime D3 for the NVIDIA dGPU." \
    "options nvidia NVreg_DynamicPowerManagement=0x02" > /etc/modprobe.d/sandevistan-nvidia-rtd3.conf
  chmod 0644 /etc/modprobe.d/sandevistan-nvidia-rtd3.conf
  if command -v omarchy-boot-rebuild >/dev/null || [[ -x /usr/share/omarchy/bin/omarchy-boot-rebuild ]]; then
    echo "Rebuilding boot images so the driver option is in the initramfs..."
    PATH=$PATH:/usr/share/omarchy/bin omarchy-boot-rebuild
  else
    echo "Rebuild your initramfs (e.g. mkinitcpio -P) so the option applies at boot." >&2
  fi
  echo "Done. Runtime D3 takes effect after the next reboot."
else
  echo "Done."
fi
