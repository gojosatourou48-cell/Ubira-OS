#!/usr/bin/env bash
# Ubira OS — Real GNOME Live ISO Builder (Ubuntu 24.04 Noble Base)
# Run on Ubuntu / Debian (or WSL2 Ubuntu) with internet access:
#   sudo bash build-ubira-gnome.sh
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run with sudo: sudo bash $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK_DIR="$SCRIPT_DIR/work"
CHROOT="$WORK_DIR/chroot"
IMAGE="$WORK_DIR/image"
OUT_ISO="$SCRIPT_DIR/ubira-os-gnome-amd64.iso"
UBUNTU_RELEASE="noble"

echo "[1/6] Installing host ISO build tools..."
apt-get update
apt-get install -y --no-install-recommends \
  debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin mtools

echo "[2/6] Bootstrapping base Ubuntu ($UBUNTU_RELEASE) rootfs..."
rm -rf "$WORK_DIR"
mkdir -p "$CHROOT" "$IMAGE/casper" "$IMAGE/boot/grub"
debootstrap --arch=amd64 --variant=minbase "$UBUNTU_RELEASE" "$CHROOT" http://archive.ubuntu.com/ubuntu/

mount --bind /dev "$CHROOT/dev"
mount --bind /dev/pts "$CHROOT/dev/pts"
mount -t proc proc "$CHROOT/proc"
mount -t sysfs sysfs "$CHROOT/sys"
trap 'umount -lf "$CHROOT/dev/pts" "$CHROOT/dev" "$CHROOT/proc" "$CHROOT/sys" 2>/dev/null || true' EXIT

echo "[3/6] Installing REAL Linux kernel, GNOME desktop, networking & Ubira apps..."
cat > "$CHROOT/etc/apt/sources.list" << 'SRC'
deb http://archive.ubuntu.com/ubuntu/ noble main restricted universe multiverse
deb http://archive.ubuntu.com/ubuntu/ noble-updates main restricted universe multiverse
deb http://security.ubuntu.com/ubuntu/ noble-security main restricted universe multiverse
SRC

chroot "$CHROOT" /bin/bash -c "
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y \
  linux-generic systemd-sysv casper discover laptop-detect os-prober \
  network-manager sudo curl wget git ca-certificates \
  gnome-shell gnome-terminal gdm3 nautilus gnome-control-center \
  firefox vlc obs-studio wine \
  fonts-dejavu fonts-noto-color-emoji

# Create Live user 'ubira' with password 'ubira'
useradd -m -s /bin/bash -G sudo ubira || true
echo 'ubira:ubira' | chpasswd
echo 'ubira-os' > /etc/hostname

# Real 'sut' wrapper: ALWAYS asks password (timestamp_timeout=0) and blocks deleting core paths
cat > /usr/local/bin/sut << 'SUTEOF'
#!/usr/bin/env bash
set -euo pipefail
for arg in \"\$@\"; do
  case \"\$arg\" in
    /boot|/boot/*|/usr|/lib|/lib64|/etc|/bin|/sbin|/vmlinuz*)
      echo '[sut] BLOCKED: core system files are protected.' >&2
      exit 1
      ;;
  esac
done
sudo -k \"\$@\"
SUTEOF
chmod 0755 /usr/local/bin/sut

# Brand /etc/os-release as Ubira OS
cat > /etc/os-release << 'OSREL'
PRETTY_NAME=\"Ubira OS (GNOME Edition)\"
NAME=\"Ubira OS\"
VERSION=\"1.0\"
ID=ubira
ID_LIKE=ubuntu
HOME_URL=\"https://github.com/adebe9875-collab/Taria\"
OSREL

# Enable NetworkManager & GDM3
systemctl enable NetworkManager gdm3 || true
apt-get clean
rm -rf /tmp/* /var/lib/apt/lists/*
"

# Copy Ubira mascot wallpaper & Taria source if present
if [[ -f "$SCRIPT_DIR/ubira-wallpaper.jpg" ]]; then
  mkdir -p "$CHROOT/usr/share/backgrounds/ubira"
  cp "$SCRIPT_DIR/ubira-wallpaper.jpg" "$CHROOT/usr/share/backgrounds/ubira/ubira.jpg"
fi
if [[ -d "$SCRIPT_DIR/Taria-source-code-source" ]]; then
  cp -r "$SCRIPT_DIR/Taria-source-code-source" "$CHROOT/opt/Taria-source-code-source"
fi

echo "[4/6] Copying Linux kernel & initrd into Live ISO..."
cp "$CHROOT"/boot/vmlinuz-* "$IMAGE/casper/vmlinuz"
cp "$CHROOT"/boot/initrd.img-* "$IMAGE/casper/initrd"

echo "[5/6] Compressing rootfs into squashfs..."
umount -lf "$CHROOT/dev/pts" "$CHROOT/dev" "$CHROOT/proc" "$CHROOT/sys" || true
mksquashfs "$CHROOT" "$IMAGE/casper/filesystem.squashfs" -e boot

cat > "$IMAGE/boot/grub/grub.cfg" << 'GRUB'
set timeout=10
set default=0

menuentry "Try Ubira OS (Live GNOME Session)" {
    linux /casper/vmlinuz boot=casper quiet splash ---
    initrd /casper/initrd
}

menuentry "Ubira OS (Safe Graphics)" {
    linux /casper/vmlinuz boot=casper nomodeset quiet splash ---
    initrd /casper/initrd
}
GRUB

echo "[6/6] Building final bootable ISO: $OUT_ISO"
grub-mkrescue -o "$OUT_ISO" "$IMAGE" -- -volid "UBIRA_OS_GNOME"
echo "DONE! Real GNOME ISO built at: $OUT_ISO"
