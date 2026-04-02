# Maintainer: canadiangamer
pkgname=cgos-installer
pkgver=2.0
pkgrel=1
pkgdesc="CGOS interactive TTY installer (dialog-based)"
arch=('any')
url="https://gitlab.com/canadiangamer/cgos-installer"
license=('MIT')
depends=('bash' 'arch-install-scripts' 'parted' 'dosfstools' 'e2fsprogs' 'dialog')
optdepends=('btrfs-progs: for btrfs filesystem support'
            'refind: rEFInd bootloader (installed during setup if selected)')

source=('cgos-install')
sha256sums=('SKIP')

package() {
    install -Dm755 cgos-install "$pkgdir/usr/local/bin/cgos-install"
}
