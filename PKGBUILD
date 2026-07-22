# Maintainer: canadiangamer
pkgname=cgos-installer
pkgver=3.0
pkgrel=1
pkgdesc="CGOS interactive TTY installer (gum-based)"
arch=('any')
url="https://gitlab.com/canadiangamer/cgos-installer"
license=('MIT')
depends=('bash' 'gum' 'arch-install-scripts' 'parted' 'gptfdisk'
         'dosfstools' 'e2fsprogs' 'util-linux' 'pciutils' 'kbd'
         'networkmanager')
optdepends=('btrfs-progs: for btrfs filesystem support'
            'xfsprogs: for xfs filesystem support'
            'grub: for BIOS/legacy or GRUB installs'
            'reflector: for mirror ranking during install')

source=('gum.sh' 'theme.sh')
sha256sums=('SKIP' 'SKIP')

package() {
    install -Dm755 "$srcdir/gum.sh" "$pkgdir/usr/share/cgos-installer/gum.sh"
    install -Dm644 "$srcdir/theme.sh" "$pkgdir/usr/share/cgos-installer/theme.sh"

    install -d "$pkgdir/usr/share/cgos-installer/lib"
    install -Dm644 -t "$pkgdir/usr/share/cgos-installer/lib" "$startdir"/lib/*.sh

    install -d "$pkgdir/usr/bin"
    ln -s /usr/share/cgos-installer/gum.sh "$pkgdir/usr/bin/cgos-install"
}
