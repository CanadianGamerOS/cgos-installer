# Maintainer: canadiangamer
pkgname=cgos-installer
pkgver=1.0
pkgrel=1
pkgdesc="CGOS interactive TTY installer"
arch=('any')
url="https://gitlab.com/canadiangamer/cgos-installer"
license=('MIT')
depends=('bash' 'arch-install-scripts' 'parted' 'dosfstools' 'e2fsprogs' 'archinstall' 'gum')

source=('cgos-install')
sha256sums=('SKIP')

package() {
    install -Dm755 cgos-install "$pkgdir/usr/local/bin/cgos-install"
}
