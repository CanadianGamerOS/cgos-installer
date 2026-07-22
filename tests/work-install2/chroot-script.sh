set -e

ln -sf "/usr/share/zoneinfo/Europe/Berlin" /etc/localtime
hwclock --systohc

sed -i "s/^#\s*\(en_US.UTF-8\s\+UTF-8\)/\1/" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "en_US.UTF-8" > /etc/locale.conf
printf 'KEYMAP=%s\n' "de" > /etc/vconsole.conf

printf '%s\n' "bioshost" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   bioshost.localdomain bioshost
HOSTS

first=1
while IFS=$'\t' read -r name pass sudoflag; do
  useradd -m -G wheel -s /bin/bash "$name"
  printf '%s:%s\n' "$name" "$pass" | chpasswd
  if [ "$first" -eq 1 ]; then
    printf 'root:%s\n' "$pass" | chpasswd
    first=0
  elif [ "$sudoflag" != "yes" ]; then
    gpasswd -d "$name" wheel >/dev/null
  fi
done < /root/cgos-users
unset name pass sudoflag

printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/wheel
chmod 440 /etc/sudoers.d/wheel

systemctl enable NetworkManager

if [ "minimal" != "minimal" ]; then
  systemctl enable sddm
fi

if [ "minimal" = "hyprland" ] && [ "vm" = "nvidia" ]; then
  sed -i 's/^MODULES=()/MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' /etc/mkinitcpio.conf
  mkinitcpio -P
fi
