# shellcheck shell=bash
# lib/packages.sh

PKGS_BASE=(base base-devel linux linux-firmware linux-headers
           networkmanager sudo git nano vim)

PKGS_FONTS=(noto-fonts noto-fonts-emoji ttf-jetbrains-mono-nerd)

# CGOS branding/defaults from the [cgos] repo — installed on every DE
PKGS_CGOS=(fastfetch-cgos cgos-defaults)

DE_PKGS_minimal=()

DE_PKGS_plasma=(plasma-meta sddm konsole dolphin firefox
                pipewire wireplumber pipewire-pulse pipewire-alsa
                cgos-colorscheme cgos-plasma-settings)

DE_PKGS_hyprland=(hyprland kitty waybar wofi sddm
                  pipewire wireplumber pipewire-pulse pipewire-alsa
                  xdg-desktop-portal-hyprland polkit-kde-agent
                  qt5-wayland qt6-wayland)

GPU_PKGS_nvidia=(nvidia-open nvidia-utils nvidia-settings lib32-nvidia-utils)
GPU_PKGS_amd=(mesa vulkan-radeon lib32-mesa lib32-vulkan-radeon)
GPU_PKGS_intel=(mesa vulkan-intel lib32-mesa lib32-vulkan-intel)
GPU_PKGS_vm=(mesa)

build_pkglist() {
  local -n de="DE_PKGS_${DE_KEY}"
  local -n gpu="GPU_PKGS_${GPU_KEY}"

  PKGS=("${PKGS_BASE[@]}")

  # bootloader
  if [[ $BOOTLOADER == systemd-boot ]]; then
    PKGS+=(efibootmgr)
  else
    PKGS+=(grub os-prober)
    $UEFI && PKGS+=(efibootmgr)
  fi

  # filesystem tools
  PKGS+=(dosfstools e2fsprogs)
  [[ $FS_KEY == btrfs ]] && PKGS+=(btrfs-progs)
  [[ $FS_KEY == xfs ]] && PKGS+=(xfsprogs)

  PKGS+=("${gpu[@]}")
  PKGS+=("${de[@]}")
  PKGS+=("${PKGS_CGOS[@]}")
  [[ $DE_KEY != minimal ]] && PKGS+=("${PKGS_FONTS[@]}")
  return 0
}
