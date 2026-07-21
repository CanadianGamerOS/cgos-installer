# Maintainer: canadiangamer
pkgname=cgos-installer
pkgver=3.0.0
pkgrel=2
pkgdesc="CGOS interactive installer (Textual TUI)"
arch=('any')
url="https://gitlab.com/canadiangamer/cgos-installer"
license=('MIT')
depends=('python' 'python-textual' 'arch-install-scripts' 'parted' 'dosfstools' 'e2fsprogs' 'gptfdisk')
makedepends=('python-build' 'python-installer' 'python-wheel' 'python-hatchling')
optdepends=('btrfs-progs: for btrfs filesystem support'
            'xfsprogs: for xfs filesystem support'
            'networkmanager: for WiFi scanning/connecting during install')

source=()
sha256sums=()

build() {
    cd "$startdir"
    python -m build --wheel --no-isolation
}

package() {
    cd "$startdir"
    python -m installer --destdir="$pkgdir" dist/*.whl
}
