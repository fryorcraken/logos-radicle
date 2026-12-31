# A Fedora machine to install on and throw away. The packages after systemd are
# the ones install.sh asks for, plus what the test itself uses.
FROM registry.fedoraproject.org/fedora:43
RUN dnf install -y -q systemd systemd-resolved util-linux procps-ng iproute gawk diffutils tar \
      podman passt git-core python3 nftables shadow-utils \
 && dnf clean all \
 && systemctl mask systemd-logind-varlink.socket console-getty.service
CMD ["/sbin/init"]
