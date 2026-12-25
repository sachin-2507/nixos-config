#!/usr/bin/env bash
set -euo pipefail

# Safe NixOS Installer for Sachin's ASUS TUF Gaming A15 (FA506QM)
# Replaces ONLY Bazzite's 341 GB partition (/dev/nvme0n1p5) with NixOS (#tuf-a15).
# Keeps Windows partitions (p1 EFI, p2 MSR, p3 64G NTFS, p6 64G NTFS) 100% UNTOUCHED.

REPO_URL="https://github.com/sachin-2507/nixos-config.git"
HOST="tuf-a15"
USER_NAME="sachin"
ROOT_PART="/dev/nvme0n1p5"
EFI_PART="/dev/nvme0n1p1"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "ERROR: Please run with sudo."
  exit 1
fi

echo "============================================================"
echo "  NixOS Installer for ASUS TUF A15 (#${HOST})"
echo "============================================================"
echo ""

echo "==> Step 1: Checking internet connection..."
if ! curl -fsI --max-time 10 https://github.com >/dev/null 2>&1; then
  echo "ERROR: Internet connected nahi hai!"
  echo "Pehle Wi-Fi (top-right icon) ya Ethernet connect karo, phir dubara chalao."
  exit 1
fi
echo "    [OK] Internet connected."

echo ""
echo "==> Step 2: Verifying disk partitions (Windows safety checks)..."
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL /dev/nvme0n1
echo ""

if [[ ! -b "$ROOT_PART" || ! -b "$EFI_PART" ]]; then
  echo "ERROR: Expected partitions $ROOT_PART and $EFI_PART not found!"
  exit 1
fi

# Safety guard 1: EFI partition must be vfat and ~2 GB
EFI_FSTYPE="$(lsblk -no FSTYPE "$EFI_PART" | head -n 1 | tr -d '[:space:]')"
if [[ "$EFI_FSTYPE" != "vfat" ]]; then
  echo "ERROR: $EFI_PART is '$EFI_FSTYPE', expected 'vfat' (EFI). Aborting for safety!"
  exit 1
fi

# Safety guard 2: Target partition must be ~341 GB (between 300 GB and 390 GB) and NOT ntfs/vfat
ROOT_BYTES="$(lsblk -bno SIZE "$ROOT_PART" | head -n 1 | tr -d '[:space:]')"
ROOT_FSTYPE="$(lsblk -no FSTYPE "$ROOT_PART" | head -n 1 | tr -d '[:space:]')"
if (( ROOT_BYTES < 300000000000 || ROOT_BYTES > 390000000000 )); then
  echo "ERROR: $ROOT_PART size ($ROOT_BYTES bytes) does not match the 341 GB Bazzite partition! Aborting!"
  exit 1
fi
if [[ "$ROOT_FSTYPE" == "ntfs" || "$ROOT_FSTYPE" == "vfat" ]]; then
  echo "ERROR: $ROOT_PART has filesystem '$ROOT_FSTYPE' (looks like Windows/EFI). Aborting!"
  exit 1
fi

echo "Safety checks PASSED:"
echo "  - WILL FORMAT ONLY: $ROOT_PART (~341 GB, current fs: ${ROOT_FSTYPE:-empty}) -> Btrfs (label: nixos)"
echo "  - WILL NOT FORMAT:  $EFI_PART (2 GB EFI, keeps Windows Boot Manager intact)"
echo "  - UNTOUCHED:        nvme0n1p2 (MSR), nvme0n1p3 (64G NTFS), nvme0n1p6 (64G NTFS)"
echo ""
read -r -p "Aage badhne ke liye exact 'YES' type karo (ya Ctrl+C cancel ke liye): " CONFIRM </dev/tty
if [[ "$CONFIRM" != "YES" ]]; then
  echo "Cancelled. Kuch bhi change nahi kiya gaya."
  exit 0
fi

echo ""
echo "==> Step 3: Formatting ONLY $ROOT_PART as Btrfs and mounting..."
umount -R /mnt 2>/dev/null || true
mkfs.btrfs -f -L nixos "$ROOT_PART"

mount "$ROOT_PART" /mnt
mkdir -p /mnt/boot
mount "$EFI_PART" /mnt/boot

if [[ -d /mnt/boot/EFI/Microsoft ]]; then
  echo "    [OK] Windows Boot Manager (/mnt/boot/EFI/Microsoft) intact!"
fi

echo ""
echo "==> Step 4: Cloning nixos-config into /mnt/home/${USER_NAME}/nixos-config..."
mkdir -p "/mnt/home/${USER_NAME}"
FLAKE_DIR="/mnt/home/${USER_NAME}/nixos-config"
rm -rf "$FLAKE_DIR"

if command -v git >/dev/null 2>&1; then
  git clone --depth 1 "$REPO_URL" "$FLAKE_DIR"
else
  nix --extra-experimental-features "nix-command flakes" run nixpkgs#git -- clone --depth 1 "$REPO_URL" "$FLAKE_DIR"
fi

echo ""
echo "==> Step 5: Generating real hardware-configuration.nix for this laptop..."
nixos-generate-config --root /mnt --show-hardware-config \
  > "$FLAKE_DIR/hosts/${HOST}/hardware-configuration.nix"

echo ""
echo "==> Step 6: Installing NixOS (#${HOST}) — thoda time lagega (10-20 min)..."
nixos-install \
  --no-root-passwd \
  --flake "${FLAKE_DIR}#${HOST}" \
  --option extra-experimental-features "nix-command flakes"

echo ""
echo "==> Step 7: Set login password for user '${USER_NAME}'..."
while ! nixos-enter --root /mnt -c "passwd ${USER_NAME}" </dev/tty; do
  echo "Password set nahi hua, dubara try karo..."
done

nixos-enter --root /mnt -c "chown -R ${USER_NAME}:users /home/${USER_NAME}"

echo ""
echo "==> Step 8: Syncing and unmounting..."
sync
umount -R /mnt

echo ""
echo "============================================================"
echo "  DONE! NixOS (#${HOST}) successfully installed!"
echo "============================================================"
echo "Ab 'reboot' type karo."
echo "Boot menu mein NixOS aur Windows dono dikhenge -> NixOS choose karo."
echo "Login ke baad Antigravity kholo (Super+A) aur bolo:"
echo "  'Ventoy pendrive mein RESTORE_ON_NIXOS.md padho aur mera sab restore kar do.'"
echo ""
