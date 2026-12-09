#!/bin/bash
# SANDEVISTAN / STEALTH: undo setup-gpu.sh. Run as root (`sdvctl remove-gpu`).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
rebuild=0
# Current and pre-0.1 file names.
for f in /etc/udev/rules.d/80-sandevistan-dgpu-pm.rules /etc/udev/rules.d/80-sandevistan-nvidia-pm.rules; do
  if [[ -e $f ]]; then rm -f -- "$f"; echo "removed $f"; fi
done
if [[ -e /etc/modprobe.d/sandevistan-nvidia-rtd3.conf ]]; then
  rm -f -- /etc/modprobe.d/sandevistan-nvidia-rtd3.conf
  echo "removed /etc/modprobe.d/sandevistan-nvidia-rtd3.conf"
  rebuild=1
fi
udevadm control --reload
for dev in /sys/bus/pci/devices/*; do
  if [[ $(<"$dev/class") == 0x03* && -e $dev/power/control && $(stat -c %G "$dev/power/control") == wheel ]]; then
    chgrp root "$dev/power/control"
    chmod 0644 "$dev/power/control"
  fi
done
if (( rebuild )); then
  PATH=$PATH:/usr/share/omarchy/bin
  if command -v omarchy-boot-rebuild >/dev/null; then omarchy-boot-rebuild; else echo "Rebuild your initramfs (mkinitcpio -P)." >&2; fi
fi
echo "Done. Takes full effect after a reboot."
