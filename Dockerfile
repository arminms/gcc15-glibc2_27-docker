# syntax=docker/dockerfile:1

# Stage 1: Build GCC 15 targeting Ubuntu 18.04 glibc 2.27
FROM ubuntu:18.04 AS gcc-builder

ARG TARGETARCH
ENV DEBIAN_FRONTEND=noninteractive

# Configure architecture-appropriate Ubuntu 18.04 mirrors (archive vs. ports)
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        MIRROR="http://ports.ubuntu.com/ubuntu-ports/"; \
    else \
        MIRROR="http://archive.ubuntu.com/ubuntu/"; \
    fi && \
    echo "deb ${MIRROR} bionic main restricted universe multiverse" > /etc/apt/sources.list && \
    echo "deb ${MIRROR} bionic-updates main restricted universe multiverse" >> /etc/apt/sources.list && \
    echo "deb ${MIRROR} bionic-security main restricted universe multiverse" >> /etc/apt/sources.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        build-essential \
        ca-certificates \
        curl \
        flex \
        bison \
        git \
        libgmp-dev \
        libmpfr-dev \
        libmpc-dev \
        zlib1g-dev && \
    rm -rf /var/lib/apt/lists/*

# Clone GCC 15 release branch / master
WORKDIR /opt/gcc-build
RUN git clone --depth 1 --branch releases/gcc-15 https://gcc.gnu.org/git/gcc.git src || \
    git clone --depth 1 https://gcc.gnu.org/git/gcc.git src

# Configure and compile C and C++ frontends
RUN mkdir build && cd build && \
    ../src/configure \
        --prefix=/opt/gcc-15 \
        --enable-languages=c,c++ \
        --disable-multilib \
        --disable-bootstrap \
        --enable-checking=release && \
    make -j$(nproc) && \
    make install-strip && \
    rm -rf /opt/gcc-build


# Stage 2: Final lightweight development container
FROM ubuntu:18.04

ARG TARGETARCH
ENV DEBIAN_FRONTEND=noninteractive

# 1. Configure architecture-appropriate mirrors and install GCC runtime dependencies
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        MIRROR="http://ports.ubuntu.com/ubuntu-ports/"; \
    else \
        MIRROR="http://archive.ubuntu.com/ubuntu/"; \
    fi && \
    echo "deb ${MIRROR} bionic main restricted universe multiverse" > /etc/apt/sources.list && \
    echo "deb ${MIRROR} bionic-updates main restricted universe multiverse" >> /etc/apt/sources.list && \
    echo "deb ${MIRROR} bionic-security main restricted universe multiverse" >> /etc/apt/sources.list && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        make \
        ninja-build \
        binutils \
        libc6-dev \
        libmpc3 \
        libmpfr6 \
        libgmp10 && \
    rm -rf /var/lib/apt/lists/*

# 2. Copy compiled GCC 15 from builder stage
COPY --from=gcc-builder /opt/gcc-15 /opt/gcc-15

# 3. Register GCC 15 library directories (x86_64 uses lib64, aarch64 uses lib)
RUN printf "/opt/gcc-15/lib64\n/opt/gcc-15/lib\n" > /etc/ld.so.conf.d/gcc-15.conf && ldconfig

# 4. Install modern CMake binary matching target architecture
RUN if [ "$TARGETARCH" = "arm64" ]; then \
        CMAKE_ARCH="aarch64"; \
    else \
        CMAKE_ARCH="x86_64"; \
    fi && \
    curl -sSL "https://github.com/Kitware/CMake/releases/download/v3.29.3/cmake-3.29.3-linux-${CMAKE_ARCH}.tar.gz" | \
    tar -xz --strip-components=1 -C /usr/local

# 5. Expose binaries and compiler environment variables
ENV PATH="/opt/gcc-15/bin:${PATH}"
ENV CC="/opt/gcc-15/bin/gcc"
ENV CXX="/opt/gcc-15/bin/g++"

WORKDIR /workspace

ENTRYPOINT ["/bin/bash", "-c"]
CMD ["cmake -B build -S . -DCMAKE_BUILD_TYPE=Release && cmake --build build -j$(nproc)"]
