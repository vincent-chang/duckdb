# syntax=docker/dockerfile:1
# manylinux2014 CI toolchain image: GCC / CMake / Ninja / Python from the
# manylinux base plus a preinstalled JDK 8 for the Java client toolchain.
# The base keeps the legacy C++ ABI, so builds must pass DUCKDB_PLATFORM
# (Makefile) / DUCKDB_EXPLICIT_PLATFORM (CMake), as the core CI does.
ARG BASE_IMAGE=quay.io/pypa/manylinux2014_x86_64@sha256:dc58399aca4cfb0de257f92e2de71b4f8421e60cce8542fcd5e28df0c0760942
FROM ${BASE_IMAGE}

COPY setup-manylinux.sh /usr/local/bin/setup-manylinux.sh
RUN chmod +x /usr/local/bin/setup-manylinux.sh \
    && setup-manylinux.sh \
    && yum clean all \
    && rm -rf /var/cache/yum

ENV JAVA_HOME=/usr/lib/jvm/jdk8
ENV PATH=${JAVA_HOME}/bin:${PATH}

WORKDIR /work
