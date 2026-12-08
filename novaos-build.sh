#!/bin/bash
# NovaOS 1.0 — script de fabrication d'ISO
# À lancer en root sur Debian 12 (bookworm) amd64, hors du PC cible.
# Prérequis : ~20 Go libres, 2 Go de RAM minimum, connexion réseau.

set -euo pipefail

NOVAOS_DIR="${NOVAOS_DIR:-$HOME/novaos-build}"
NOVAOS_VER="1.0"
ISO_OUT="novaos-${NOVAOS_VER}-amd64.hybrid.iso"

if [ "$(id -u)" -ne 0 ]; then echo "Lance-moi en root." >&2; exit 1; fi

echo "== 1/8 Installation de l'atelier =="
apt-get update
apt-get install -y --no-install-recommends \
  live-build debootstrap squashfs-tools xorriso isolinux \
  syslinux-common syslinux-efi grub-pc-bin grub-efi-amd64-bin \
  mtools dosfstools qemu-system-x86

echo "== 2/8 Création de l'arborescence =="
rm -rf "$NOVAOS_DIR"
mkdir -p "$NOVAOS_DIR"
cd "$NOVAOS_DIR"
mkdir -p config/package-lists config/includes.chroot config/hooks/live \
         config/bootloaders/grub-pc config/binary

echo "== 3/8 Configuration live-build =="
lb config \
  --distribution bookworm \
  --architectures amd64 \
  --binary-images iso-hybrid \
  --bootloader grub-pc \
  --debian-installer none \
  --archive-areas "main contrib non-free non-free-firmware" \
  --apt-recommends false \
  --iso-application "NovaOS" \
  --iso-publisher "NovaOS Project" \
  --iso-volume "NOVAOS_1_0" \
  --bootappend-live "boot=live components username=nova hostname=novaos \
locales=fr_FR.UTF-8 keyboard-layouts=fr keyboard-variant=azerty timezone=Europe/Paris \
quiet splash"

echo "== 4/8 Listes de paquets =="
cat > config/package-lists/novaos.list.chroot <<'EOF'
lxqt-core
lxqt-session
openbox
lightdm
lightdm-gtk-greeter
lxqt-policykit
policykit-1
firefox-esr
network-manager
network-manager-gnome
lxqt-powermanagement
pavucontrol
xarchiver
mousepad
lximage-qt
qpdfview
galculator
squashfs-tools
calamares
calamares-settings-debian
zram-tools
fonts-dejavu
papirus-icon-theme
grub-pc
os-prober
linux-image-amd64
live-boot
live-config
EOF

echo "== 5/8 Branding, bureau et verrouillage Firefox =="
CHROOT=config/includes.chroot

# --- Logo SVG ---
mkdir -p "$CHROOT/usr/share/novaos" "$CHROOT/usr/share/icons"
cat > "$CHROOT/usr/share/novaos/logo.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <defs><radialGradient id="g"><stop offset="0%" stop-color="#fff"/>
  <stop offset="55%" stop-color="#7fb2ff"/><stop offset="100%" stop-color="#0b2a5b"/></radialGradient></defs>
  <rect width="256" height="256" rx="48" fill="#0b2a5b"/>
  <path d="M128 128 L128 24 M128 128 L232 128 M128 128 L128 232 M128 128 L24 128
           M128 128 L201 55 M128 128 L201 201 M128 128 L55 201 M128 128 L55 55"
        stroke="url(#g)" stroke-width="14" stroke-linecap="round"/>
  <circle cx="128" cy="128" r="26" fill="#fff"/>
</svg>
EOF
cp "$CHROOT/usr/share/novaos/logo.svg" "$CHROOT/usr/share/icons/novaos.svg"

# --- Branding Calamares ---
BRAND="$CHROOT/etc/calamares/branding/novaos"
mkdir -p "$BRAND"
cp "$CHROOT/usr/share/novaos/logo.svg" "$BRAND/logo.svg"
cat > "$BRAND/branding.desc" <<'EOF'
componentName: novaos
strings:
  productName: NovaOS
  shortProductName: NovaOS
  version: 1.0
  shortVersion: "1.0"
  bootloaderEntryName: NovaOS
  productUrl: https://novaos.example
  supportUrl: https://novaos.example/entraide
  versionedName: NovaOS 1.0
  shortVersionedName: NovaOS 1.0
images:
  productLogo: "logo.svg"
  productIcon: "logo.svg"
  productWelcome: "logo.svg"
slideshow: "show.qml"
style: "stylesheet.qss"
EOF
cat > "$BRAND/stylesheet.qss" <<'EOF'
QPushButton { padding: 6px 18px; border-radius: 4px; }
#sidebarApp { background: #0b2a5b; color: #ffffff; }
#sidebarMenu QLabel { color: #c9d8f0; padding: 4px; }
#sidebarMenu QLabel[isCurrent="true"] { color: #ffffff; font-weight: bold; }
CalamaresWindow { background: #f4f6fa; }
EOF
cat > "$BRAND/show.qml" <<'EOF'
import QtQuick 2.0
Rectangle {
    color: "#0b2a5b"
    Column {
        anchors.centerIn: parent
        spacing: 24
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: "NovaOS s'installe"; color: "#fff"
               font.pixelSize: 40; font.bold: true }
        Text { anchors.horizontalCenter: parent.horizontalCenter
               text: "Léger. Simple. À toi."
               color: "#a8c4ec"; font.pixelSize: 20 }
    }
}
EOF

# --- settings.conf : déroulé type Windows ---
mkdir -p "$CHROOT/etc/calamares"
cat > "$CHROOT/etc/calamares/settings.conf" <<'EOF'
---
modules-search: [ local, /usr/lib/calamares/modules ]
instances:
  - id: partition
    config: partition.conf
sequence:
  - show:
      - welcome
      - locale
      - keyboard
      - partition
      - users
      - summary
  - exec:
      - partition
      - mount
      - unpackfs
      - machineid
      - fstab
      - locale
      - keyboard
      - localecfg
      - networkcfg
      - hwclock
      - services-systemd
      - bootloader-config
      - grubcfg
      - bootloader
      - packages
      - luksbootkeyfile
      - plymouth
      - umount
      - shellprocess@novaos-finalize
  - show:
      - finished
branding: novaos
prompt-install: false
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
quit-at-end: false
EOF

# --- module shellprocess de finalisation ---
mkdir -p "$CHROOT/etc/calamares/modules"
cat > "$CHROOT/etc/calamares/modules/shellprocess@novaos-finalize.conf" <<'EOF'
dontChroot: false
timeout: 300
script:
  - "/usr/local/bin/novaos-finalize"
EOF
cat > "$CHROOT/usr/local/bin/novaos-finalize" <<'EOF'
#!/bin/sh
update-alternatives --set x-www-browser /usr/bin/firefox-esr || true
cat > /etc/xdg/mimeapps.list <<'INNER'
[Default Applications]
text/html=firefox-esr.desktop
x-scheme-handler/http=firefox-esr.desktop
x-scheme-handler/https=firefox-esr.desktop
INNER
chmod 644 /etc/xdg/mimeapps.list
EOF
chmod +x "$CHROOT/usr/local/bin/novaos-finalize"

# --- politique Firefox ---
mkdir -p "$CHROOT/etc/firefox/policies"
cat > "$CHROOT/etc/firefox/policies/policies.json" <<'EOF'
{
  "policies": {
    "DontCheckDefaultBrowser": true,
    "OverrideFirstRunPage": "",
    "Homepage": { "URL": "file:///usr/share/novaos/accueil.html", "StartPage": "homepage" },
    "DisableTelemetry": true,
    "DisableFirefoxStudies": true,
    "DisablePocket": true,
    "DisableFormHistory": false,
    "ExtensionSettings": {
      "uBlock0@raymondhill.net": {
        "installation_mode": "force_installed",
        "install_url": "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi"
      }
    }
  }
}
EOF
cat > "$CHROOT/usr/share/novaos/accueil.html" <<'EOF'
<!doctype html><html lang="fr"><meta charset="utf-8">
<title>NovaOS</title>
<body style="font:16px system-ui;background:#0b2a5b;color:#eaf1fb;
             display:grid;place-items:center;height:100vh;margin:0">
<div style="text-align:center;max-width:40ch">
<h1 style="font-size:2.2em;margin:.2em">NovaOS</h1>
<p>Ton système est prêt. Firefox est ton navigateur par défaut.</p>
<p style="opacity:.65">Menu Démarrer en bas à gauche pour tout le reste.</p>
</div></body></html>
EOF

# --- autologin + lancement auto de Calamares en session live ---
mkdir -p "$CHROOT/etc/lightdm/lightdm.conf.d"
cat > "$CHROOT/etc/lightdm/lightdm.conf.d/50-novaos.conf" <<'EOF'
[Seat:*]
autologin-user=nova
autologin-user-timeout=0
user-session=lxqt
greeter-session=lightdm-gtk-greeter
EOF
mkdir -p "$CHROOT/etc/xdg/autostart"
cat > "$CHROOT/etc/xdg/autostart/calamares.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Installer NovaOS
Exec=sh -c 'sleep 4; calamares -d'
Icon=novaos
Terminal=false
X-LXQt-Autostart-enabled=true
EOF

# --- réglages performance ---
mkdir -p "$CHROOT/etc/sysctl.d" "$CHROOT/etc/default"
echo -e "ALGO=zstd\nPERCENT=50" > "$CHROOT/etc/default/zramswap"
printf 'vm.swappiness=10\nvm.vfs_cache_pressure=50\n' > "$CHROOT/etc/sysctl.d/99-novaos.conf"
mkdir -p "$CHROOT/etc/skel/.config/openbox"
cat > "$CHROOT/etc/skel/.config/openbox/rc.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <theme><name>Clearlooks</name><font place="ActiveWindow">
    <name>DejaVu Sans</name><size>10</size></font></theme>
  <desktops><number>2</number></desktops>
  <applications/>
</openbox_config>
EOF

echo "== 6/8 Hook chroot =="
cat > config/hooks/live/0100-novaos.hook.chroot <<'EOF'
#!/bin/sh
set -e
# polices et locales FR
sed -i 's/^# *fr_FR.UTF-8/fr_FR.UTF-8/' /etc/locale.gen || true
locale-gen || true
echo "LANG=fr_FR.UTF-8" > /etc/default/locale
# désactivation du compositeur openbox
sed -i 's|<compositing>.*</compositing>||' /etc/xdg/openbox/rc.xml 2>/dev/null || true
# zram au démarrage
systemctl enable zramswap.service 2>/dev/null || true
# le live user a les droits admin
echo "nova ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/live
chmod 440 /etc/sudoers.d/live
# nettoyage
apt-get clean
rm -rf /var/lib/apt/lists/*
EOF
chmod +x config/hooks/live/0100-novaos.hook.chroot

echo "== 7/8 Menu de démarrage =="
cat > config/bootloaders/grub-pc/grub.cfg <<'EOF'
set default="0"
set timeout="8"
menuentry "Installer NovaOS 1.0" {
    linux /live/vmlinuz boot=live components username=nova hostname=novaos \
      locales=fr_FR.UTF-8 keyboard-layouts=fr quiet splash
    initrd /live/initrd.img
}
menuentry "Essayer NovaOS sans installer" {
    linux /live/vmlinuz boot=live components username=nova hostname=novaos \
      locales=fr_FR.UTF-8 keyboard-layouts=fr quiet splash
    initrd /live/initrd.img
}
menuentry "NovaOS — mode sans échec (nomodeset)" {
    linux /live/vmlinuz boot=live components username=nova hostname=novaos \
      locales=fr_FR.UTF-8 keyboard-layouts=fr nomodeset quiet
    initrd /live/initrd.img
}
EOF

echo "== 8/8 Compilation (30 à 60 min selon la machine) =="
lb build

mv live-image-amd64.hybrid.iso "$ISO_OUT"
sha256sum "$ISO_OUT" > "$ISO_OUT.sha256"

echo
echo "ISO prête : $(pwd)/$ISO_OUT"
echo "Taille    : $(du -h "$ISO_OUT" | cut -f1)"
echo "Empreinte : $(cat "$ISO_OUT.sha256")"
echo
echo "Test immédiat en machine virtuelle BIOS Legacy :"
echo "  qemu-system-x86_64 -m 4096 -smp 2 -cdrom $ISO_OUT -vga std -machine pc"