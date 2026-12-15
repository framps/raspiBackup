#!/bin/bash
VERSION=6.6.85
# install the tools, download and extract the kernel sources only if they are missing
if ! command -v aarch64-linux-gnu-gcc >/dev/null; then
	sudo apt install gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
	  qemubuilder qemu-system-gui qemu-system-arm qemu-utils qemu-system-data qemu-system \
	  bison flex guestfs-tools libssl-dev telnet xz-utils
fi

[[ -f linux-${VERSION}.tar.xz ]] || wget https://cdn.kernel.org/pub/linux/kernel/v${VERSION//.*/.x}/linux-${VERSION}.tar.xz
[[ -d linux-${VERSION} ]] || tar -xvJf linux-${VERSION}.tar.xz

cd linux-${VERSION} || exit 1

ARCH=arm64 CROSS_COMPILE=/bin/aarch64-linux-gnu- make defconfig
ARCH=arm64 CROSS_COMPILE=/bin/aarch64-linux-gnu- make kvm_guest.config
ARCH=arm64 CROSS_COMPILE=/bin/aarch64-linux-gnu- make -j8

cp arch/arm64/boot/Image ../kernel
cd ..

