set -e

ln -sf "/usr/share/zoneinfo/America/Toronto" /etc/localtime
hwclock --systohc

sed -i "s/^#\s*\(en_CA.UTF-8\s\+UTF-8\)/\1/" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "en_CA.UTF-8" > /etc/locale.conf
printf 'KEYMAP=%s\n' "us" > /etc/vconsole.conf

printf '%s\n' "testhost" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   testhost.localdomain testhost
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

if [ "hyprland" != "minimal" ]; then
  systemctl enable sddm
fi

if [ "hyprland" = "hyprland" ] && [ "nvidia" = "nvidia" ]; then
  sed -i 's/^MODULES=()/MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' /etc/mkinitcpio.conf
  mkinitcpio -P
fi
