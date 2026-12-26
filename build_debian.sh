#!/bin/bash
ty_VERSION=$1
BUILD_VERSION=$2
ARCH=${3:-amd64}  # Default to amd64 if no architecture specified

if [ -z "$ty_VERSION" ] || [ -z "$BUILD_VERSION" ]; then
    echo "Usage: $0 <ty_version> <build_version> [architecture]"
    echo "Example: $0 1.5.0 1 arm64"
    echo "Example: $0 1.5.0 1 all    # Build for all architectures"
    echo "Supported architectures: amd64, arm64, armel, armhf, ppc64el, s390x, riscv64, i386, all"
    exit 1
fi

# Upstream tags have no prefix (e.g. 1.5.0).
UPSTREAM_URL="https://github.com/astral-sh/ty/releases/download/${ty_VERSION}"

# Map a Debian architecture to upstream's asset name. Static musl builds where
# upstream has them (no library dependencies at all), glibc builds otherwise.
# Same choice as ruff-debian.
get_ty_release() {
    case "$1" in
        "amd64")   echo "ty-x86_64-unknown-linux-musl" ;;
        "arm64")   echo "ty-aarch64-unknown-linux-musl" ;;
        "armel")   echo "ty-arm-unknown-linux-musleabihf" ;;
        "armhf")   echo "ty-armv7-unknown-linux-musleabihf" ;;
        "ppc64el") echo "ty-powerpc64le-unknown-linux-gnu" ;;
        "s390x")   echo "ty-s390x-unknown-linux-gnu" ;;
        "riscv64") echo "ty-riscv64gc-unknown-linux-gnu" ;;
        "i386")    echo "ty-i686-unknown-linux-musl" ;;
        *)         echo "" ;;
    esac
}

# Depends per architecture. The musl builds are static: no Depends line at all.
# The glibc builds' floor, measured with
# readelf --dyn-syms -W ty | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1
# is 2.17 (ppc64el, s390x) and 2.30 (riscv64), below every suite's glibc.
# riscv64 also links libatomic.
get_ty_depends() {
    case "$1" in
        "ppc64el"|"s390x") echo "libc6 (>= 2.17), libgcc-s1" ;;
        "riscv64")         echo "libc6 (>= 2.30), libgcc-s1, libatomic1" ;;
        *)                 echo "" ;;
    esac
}

# Download a release tarball, check it against upstream's .sha256 file and
# extract it. The tarball holds <release>/ty.
download_release() {
    local release=$1

    rm -rf "$release" "${release}.tar.gz" "${release}.tar.gz.sha256" || true

    if ! wget -q "${UPSTREAM_URL}/${release}.tar.gz" "${UPSTREAM_URL}/${release}.tar.gz.sha256"; then
        echo "❌ Failed to download ${release}.tar.gz"
        return 1
    fi

    if ! sha256sum -c --quiet "${release}.tar.gz.sha256"; then
        echo "❌ ${release}.tar.gz does not match upstream's sha256"
        return 1
    fi

    if ! tar -xzf "${release}.tar.gz"; then
        echo "❌ Failed to extract ${release}.tar.gz"
        return 1
    fi
    rm -f "${release}.tar.gz" "${release}.tar.gz.sha256"

    if [ ! -f "$release/ty" ]; then
        echo "❌ Unexpected tarball layout for $release (missing $release/ty)"
        return 1
    fi
    chmod +x "$release/ty"
}

# Shell completions come from running ty, and they are the same for every
# architecture, so they are generated once with the binary that runs on this
# machine (the other arches' binaries can't run in the amd64 build image).
generate_completions() {
    local native_arch native_release

    case "$(uname -m)" in
        x86_64)        native_arch=amd64 ;;
        aarch64|arm64) native_arch=arm64 ;;
        *) echo "❌ No ty binary runs on $(uname -m) to generate completions"; return 1 ;;
    esac
    native_release=$(get_ty_release "$native_arch")

    if ! download_release "$native_release"; then
        echo "❌ Failed to download ty to generate completions"
        return 1
    fi

    rm -rf completions
    if ! sh debian/gen-completions.sh "$native_release/ty" completions; then
        echo "❌ Failed to generate shell completions"
        return 1
    fi
    rm -rf "$native_release"
}

build_architecture() {
    local build_arch=$1
    local ty_release

    ty_release=$(get_ty_release "$build_arch")
    if [ -z "$ty_release" ]; then
        echo "❌ Unsupported architecture: $build_arch"
        echo "Supported architectures: amd64, arm64, armel, armhf, ppc64el, s390x, riscv64, i386"
        return 1
    fi

    echo "Building for architecture: $build_arch using $ty_release"

    if ! download_release "$ty_release"; then
        echo "❌ Failed to prepare ty binary for $build_arch"
        return 1
    fi

    # One package for every suite: upstream ships one binary per architecture.
    # The fixed ~griffo keeps it below a distro's own build of the same version.
    FULL_VERSION="$ty_VERSION-${BUILD_VERSION}~griffo_${build_arch}"
    echo "  Building $FULL_VERSION"

    if ! docker build . -t "ty-$build_arch" \
        --build-arg ty_VERSION="$ty_VERSION" \
        --build-arg BUILD_VERSION="$BUILD_VERSION" \
        --build-arg FULL_VERSION="$FULL_VERSION" \
        --build-arg ARCH="$build_arch" \
        --build-arg TY_RELEASE="$ty_release" \
        --build-arg TY_DEPENDS="$(get_ty_depends "$build_arch")"; then
        echo "❌ Failed to build Docker image for $build_arch"
        return 1
    fi

    id="$(docker create "ty-$build_arch")"
    if ! docker cp "$id:/ty_$FULL_VERSION.deb" - > "./ty_$FULL_VERSION.deb"; then
        echo "❌ Failed to extract .deb package for $build_arch"
        return 1
    fi
    docker rm "$id" >/dev/null || true

    if ! tar -xf "./ty_$FULL_VERSION.deb"; then
        echo "❌ Failed to extract .deb contents for $build_arch"
        return 1
    fi

    rm -rf "$ty_release" || true

    echo "✅ Successfully built for $build_arch"
    return 0
}

if ! generate_completions; then
    exit 1
fi

if [ "$ARCH" = "all" ]; then
    echo "🚀 Building ty $ty_VERSION-$BUILD_VERSION for all supported architectures..."
    echo ""

    ARCHITECTURES=("amd64" "arm64" "armel" "armhf" "ppc64el" "s390x" "riscv64" "i386")

    for build_arch in "${ARCHITECTURES[@]}"; do
        echo "==========================================="
        echo "Building for architecture: $build_arch"
        echo "==========================================="

        if ! build_architecture "$build_arch"; then
            echo "❌ Failed to build for $build_arch"
            exit 1
        fi

        echo ""
    done

    echo "🎉 All architectures built successfully!"
    echo "Generated packages:"
    ls -la ty_*.deb
else
    if ! build_architecture "$ARCH"; then
        exit 1
    fi
fi

rm -rf completions
