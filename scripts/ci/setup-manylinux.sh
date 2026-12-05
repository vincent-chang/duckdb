#!/usr/bin/env bash
# Bootstraps the manylinux2014 CI image: CentOS 7 packages, JDK 8, Ninja.
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
    echo "error: setup-manylinux.sh must run as root" >&2
    exit 1
fi

arch="$(uname -m)"
case "$arch" in
    x86_64)
        vault_path="centos/7.9.2009"
        mirror_path="7.9.2009"
        ;;
    aarch64)
        vault_path="altarch/7.9.2009"
        mirror_path="altarch/7.9.2009"
        ;;
    *)
        echo "error: unsupported architecture: $arch" >&2
        exit 1
        ;;
esac

# CentOS 7 is EOL and vault.centos.org does not always serve the sqlite
# metadata, so probe several vault mirrors and keep the first complete one.
mirrors=(
    "https://vault.centos.org/${vault_path}"
    "https://mirrors.aliyun.com/centos-vault/${mirror_path}"
    "https://mirrors.tuna.tsinghua.edu.cn/centos-vault/${mirror_path}"
    "https://repo.huaweicloud.com/centos-vault/${mirror_path}"
    "https://mirrors.cloud.tencent.com/centos-vault/${mirror_path}"
    "https://mirrors.ustc.edu.cn/centos-vault/${mirror_path}"
)
repo_root=""
for candidate in "${mirrors[@]}"; do
    if ! curl -fsSL --max-time 20 "$candidate/os/$arch/repodata/repomd.xml" -o /tmp/repomd.xml; then
        continue
    fi
    primary_db="$(grep -oP '(?<=href=")[^"]*primary\.sqlite\.bz2' /tmp/repomd.xml | head -n1)"
    if [[ -z "$primary_db" ]] || ! curl -fsIL --max-time 30 "$candidate/os/$arch/$primary_db" >/dev/null; then
        continue
    fi
    repo_root="$candidate"
    break
done
if [[ -z "$repo_root" ]]; then
    echo "error: no usable CentOS 7 vault mirror found" >&2
    exit 1
fi
echo "using CentOS 7 vault mirror: $repo_root"

# The image ships repos that point at dead or partially blocked endpoints; only
# the mirror selected above is queried during the build.
find /etc/yum.repos.d -maxdepth 1 -name '*.repo' -exec mv {} {}.disabled \;
cat > /etc/yum.repos.d/ci-centos-vault.repo <<EOF
[base]
name=CentOS-7 - Base
baseurl=${repo_root}/os/\$basearch/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-7

[updates]
name=CentOS-7 - Updates
baseurl=${repo_root}/updates/\$basearch/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-7

[extras]
name=CentOS-7 - Extras
baseurl=${repo_root}/extras/\$basearch/
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-CentOS-7
EOF

# gtest-devel is only published in EPEL for CentOS 7.
epel_candidates=(
    "https://archives.fedoraproject.org/pub/archive/epel/7"
    "https://dl.fedoraproject.org/pub/archive/epel/7"
)
epel_root=""
for candidate in "${epel_candidates[@]}"; do
    if curl -fsSL --max-time 20 "$candidate/$arch/repodata/repomd.xml" -o /tmp/epel-repomd.xml; then
        epel_root="$candidate"
        break
    fi
done
if [[ -z "$epel_root" ]]; then
    echo "error: no usable EPEL 7 archive found" >&2
    exit 1
fi
curl -fsSL --max-time 60 https://dl.fedoraproject.org/pub/epel/RPM-GPG-KEY-EPEL-7 \
    -o /etc/pki/rpm-gpg/RPM-GPG-KEY-EPEL-7
cat > /etc/yum.repos.d/epel.repo <<EOF
[epel]
name=Extra Packages for Enterprise Linux 7 - \$basearch
baseurl=${epel_root}/\$basearch/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-EPEL-7
EOF

yum clean all
yum install -y \
    flex bison \
    zip unzip tar patch libtool \
    openssl-devel libcurl-devel zlib-devel expat-devel krb5-devel unixODBC-devel \
    fuse3 fuse3-libs fuse3-devel \
    perl-IPC-Cmd perl-Time-Piece perl-CPAN \
    tcl tk gettext \
    gtest-devel \
    java-1.8.0-openjdk-devel

# Stable JAVA_HOME regardless of the release-specific openjdk package path.
jdk_home="$(dirname "$(dirname "$(readlink -f "$(command -v javac)")")")"
ln -sfn "$jdk_home" /usr/lib/jvm/jdk8

# DuckDB drives CMake through Ninja, and the image has no python3 on PATH.
python_bin=""
for candidate in \
    /opt/python/cp312-cp312 \
    /opt/python/cp313-cp313 \
    /opt/python/cp311-cp311 \
    /opt/python/cp310-cp310 \
    /opt/python/cp314-cp314 \
    /opt/python/cp315-cp315 \
    /opt/python/cp39-cp39; do
    if [[ -x "$candidate/bin/python3" ]]; then
        python_bin="$candidate/bin/python3"
        break
    fi
done
if [[ -z "$python_bin" ]]; then
    echo "error: no Python 3 interpreter under /opt/python" >&2
    exit 1
fi

ln -sfn "$python_bin" /usr/local/bin/python3
ln -sfn "$(dirname "$python_bin")/pip3" /usr/local/bin/pip3
"$python_bin" -m pip install --no-cache-dir "ninja==1.13.2"
ln -sfn "$(dirname "$python_bin")/ninja" /usr/local/bin/ninja

java -version
javac -version
ninja --version
cmake --version
