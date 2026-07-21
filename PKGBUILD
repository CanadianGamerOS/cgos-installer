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
            'iwd: for WiFi scanning/connecting during install (ships by default on the Arch live ISO)'
            'networkmanager: alternative WiFi backend, only if the live ISO was customized to include it')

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
