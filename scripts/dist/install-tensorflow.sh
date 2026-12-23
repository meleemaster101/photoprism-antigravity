#!/usr/bin/env bash

# Installs the TensorFlow libraries on Linux.
# bash <(curl -s https://raw.githubusercontent.com/photoprism/photoprism/develop/scripts/dist/install-tensorflow.sh)

PATH="/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin:/scripts:$PATH"

set -e

TF_VERSION=${TF_VERSION:-2.18.0}

# Determine target architecture.
if [[ $PHOTOPRISM_ARCH ]]; then
  SYSTEM_ARCH=$PHOTOPRISM_ARCH
else
  SYSTEM_ARCH=$(uname -m)
fi

DESTARCH=${BUILD_ARCH:-$SYSTEM_ARCH}

case $DESTARCH in
  amd64 | AMD64 | x86_64 | x86-64)
    DESTARCH=amd64
    ;;

  arm64 | ARM64 | aarch64)
    DESTARCH=arm64
    ;;

  arm | ARM | aarch | armv7l | armhf)
    DESTARCH=arm
    ;;

  *)
    echo "Unsupported Machine Architecture: \"$DESTARCH\"" 1>&2
    exit 1
    ;;
esac

if [[ $1 == "auto" ]]; then
  TF_DRIVER="auto";
  DESTDIR="/usr";
elif [[ $1 == "gpu" ]]; then
  TF_DRIVER="gpu";
  DESTDIR="/usr";
else
  DESTDIR=$(realpath "${1:-/usr}")
fi

TMPDIR=${TMPDIR:-/tmp}

# Abort when the destination cannot be written. Testing the directory rather than comparing it
# against a list of system directories also covers a root-owned prefix such as the package
# layout, which would otherwise fail later in the extract.
if [[ $(id -u) != "0" ]] && [[ -d $DESTDIR ]] && [[ ! -w $DESTDIR ]]; then
  echo "Error: Run ${0##*/} as root to install in \"$DESTDIR\"!" 1>&2
  exit 1
fi

mkdir -p "$DESTDIR"

if [[ $DESTARCH != "amd64" ]]; then
  TF_DRIVER=""
fi

if [[ $TF_DRIVER == "auto" ]]; then
  echo "Detecting driver..."

  CPU_DETECTED=$(lshw -c processor -json 2>/dev/null)

  if [[ $(echo "${CPU_DETECTED}" | jq -r '.[0].capabilities.avx512_vnni') == "true" ]]; then
    TF_DRIVER="avx512"
    echo "✅ Your CPU supports AVX512-VNNI Vector Neural Network Instructions."
    if [[ $(lshw -c display -json 2>/dev/null | jq -r '.[0].configuration.driver') == "nvidia" ]]; then
      echo "✅ You can optionally install the tensorflow-gpu version as an Nvidia GPU was detected."
    fi
  elif [[ $(echo "${CPU_DETECTED}" | jq -r '.[0].capabilities.avx_vnni') == "true" ]]; then
    TF_DRIVER="vnni"
    echo "✅ Your CPU supports AVX-VNNI Vector Neural Network Instructions."
    if [[ $(lshw -c display -json 2>/dev/null | jq -r '.[0].configuration.driver') == "nvidia" ]]; then
      echo "✅ You can optionally install the tensorflow-gpu version as an Nvidia GPU was detected."
    fi
  elif [[ $(echo "${CPU_DETECTED}" | jq -r '.[0].capabilities.avx2') == "true" ]]; then
    TF_DRIVER="avx2"
    echo "✅ Your CPU supports AVX2 vector instructions."
  elif [[ $(echo "${CPU_DETECTED}" | jq -r '.[0].capabilities.avx') == "true" ]]; then
    TF_DRIVER="avx"
    echo "✅ Your CPU supports AVX vector instructions."
  elif [[ $(echo "${CPU_DETECTED}" | jq -r '.[0].capabilities.ssse3') == "true" ]]; then
    TF_DRIVER="ssse3"
    echo "✅ Your CPU supports SSSE3 instructions."
  else
    TF_DRIVER=""
    echo "❌ Your CPU does not support any AVX instructions."
  fi
fi

if [[ -z $TF_DRIVER ]]; then
  echo "Installing TensorFlow ${TF_VERSION} for ${DESTARCH^^} in \"$DESTDIR\"..."
  INSTALL_FILE="${DESTARCH}/libtensorflow-${DESTARCH}-${TF_VERSION}.tar.gz"
else
  echo "Installing TensorFlow ${TF_VERSION} for ${DESTARCH^^}-${TF_DRIVER^^} in \"$DESTDIR\"..."
  INSTALL_FILE="${DESTARCH}/libtensorflow-${DESTARCH}-${TF_DRIVER}-${TF_VERSION}.tar.gz"
fi

EXPECTED_SHA256=""
if [[ $TF_VERSION == "2.18.0" ]]; then
  case "$INSTALL_FILE" in
    "amd64/libtensorflow-amd64-2.18.0.tar.gz")
      EXPECTED_SHA256="b8ed0768b249c410d44a3b22dc9275ca6a03bd849d915098d1cb126438003bf1"
      ;;
    "arm64/libtensorflow-arm64-2.18.0.tar.gz")
      EXPECTED_SHA256="1eeaec48acd0bb47629d209e291988fc9c6e23b705548038f92798e20d08d499"
      ;;
    "amd64/libtensorflow-amd64-avx-2.18.0.tar.gz")
      EXPECTED_SHA256="213014d87a1fea4bbff0021fcb8c0462c32915afac4e05de44cb65dbfa990a96"
      ;;
    "amd64/libtensorflow-amd64-avx2-2.18.0.tar.gz")
      EXPECTED_SHA256="91eff1195e4932e2d6731f6c0de77431d87d5395030194942790d92087d7b119"
      ;;
    "amd64/libtensorflow-amd64-avx512-2.18.0.tar.gz")
      EXPECTED_SHA256="84564f451d6404f85f343a7894082e3d5e749126e1f3493614233862114f9344"
      ;;
    "amd64/libtensorflow-amd64-vnni-2.18.0.tar.gz")
      EXPECTED_SHA256="2b18484d856fef4d986370758dccb6ed3585f0d9be42765d6c031d471278f4f0"
      ;;
    "amd64/libtensorflow-amd64-ssse3-2.18.0.tar.gz")
      EXPECTED_SHA256="12bd624bbc0833e2c9478aa2fefa29067d119c0c27b90d328fb94fcf00e48a80"
      ;;
    "amd64/libtensorflow-amd64-gpu-2.18.0.tar.gz")
      EXPECTED_SHA256="6ca25aae03548cf76f6f68f00bdf53ec39710f08cee23bf6419b9e6e27feca5c"
      ;;
  esac
fi

EXPECTED_SHA256="${TF_SHA256:-$EXPECTED_SHA256}"
if [[ ! $EXPECTED_SHA256 =~ ^[0-9a-fA-F]{64}$ ]]; then
  echo "Error: no valid SHA-256 checksum pinned for '${INSTALL_FILE}'. Set TF_SHA256 to install it." 1>&2
  exit 1
fi

tf_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

if [ -f "$TMPDIR/$INSTALL_FILE" ]; then
  ACTUAL_SHA256=$(tf_sha256 "$TMPDIR/$INSTALL_FILE")
  if [[ ${EXPECTED_SHA256,,} != "${ACTUAL_SHA256,,}" ]]; then
    echo "Cached archive \"$TMPDIR/$INSTALL_FILE\" failed checksum, re-downloading..."
    rm -f "$TMPDIR/$INSTALL_FILE"
  fi
fi

if [ ! -f "$TMPDIR/$INSTALL_FILE" ]; then
  URL="https://dl.photoprism.app/tensorflow/${INSTALL_FILE}"
  echo "Downloading ${DESTARCH} libs from \"$URL\". Please wait."
  curl --create-dirs -fsSL -o "$TMPDIR/$INSTALL_FILE" "$URL"
fi

if [ ! -f "$TMPDIR/$INSTALL_FILE" ]; then
  echo "Fatal: \"$TMPDIR/$INSTALL_FILE\" not found" >&2
  exit 1
fi

echo "Verifying checksum..."
ACTUAL_SHA256=$(tf_sha256 "$TMPDIR/$INSTALL_FILE")
if [[ ${EXPECTED_SHA256,,} != "${ACTUAL_SHA256,,}" ]]; then
  echo "Error: SHA-256 mismatch for \"$INSTALL_FILE\"." >&2
  echo "  expected: ${EXPECTED_SHA256}" >&2
  echo "  actual:   ${ACTUAL_SHA256}" >&2
  rm -f "$TMPDIR/$INSTALL_FILE"
  exit 1
fi
echo "Checksum OK (${ACTUAL_SHA256})."

echo "Extracting \"$TMPDIR/$INSTALL_FILE\" to \"$DESTDIR\"."
tar --overwrite --no-same-owner --mode=755 -C "$DESTDIR" -xzf "$TMPDIR/$INSTALL_FILE"

if [[ $DESTDIR == "/usr" || $DESTDIR == "/usr/local" ]]; then
  echo "Running \"ldconfig\"..."
  ldconfig
else
  echo "Running \"ldconfig -n $DESTDIR/lib\"..."
  ldconfig -n "$DESTDIR/lib"
fi

echo "Done."
