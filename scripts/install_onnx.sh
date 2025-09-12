#!/usr/bin/env bash

# Debug: Print all received arguments
echo "DEBUG: All arguments: $@"
echo "DEBUG: \$1 (ONNX_VERSION): '$1'"
echo "DEBUG: \$2 (ONNX_OS): '$2'"
echo "DEBUG: \$3 (TARGETPLATFORM): '$3'"
echo "DEBUG: \$4 (SAVE_PATH): '$4'"

ONNX_VERSION=$1
ONNX_OS=$2
TARGETPLATFORM=$3
SAVE_PATH=${4:-"./onnx-runtime"}

echo "DEBUG: After assignment:"
echo "DEBUG: ONNX_VERSION='$ONNX_VERSION'"
echo "DEBUG: ONNX_OS='$ONNX_OS'"
echo "DEBUG: TARGETPLATFORM='$TARGETPLATFORM'"
echo "DEBUG: SAVE_PATH='$SAVE_PATH'"

ONNX_DOWNLOAD_FILE="onnxruntime-$ONNX_OS"
echo "DEBUG: Initial ONNX_DOWNLOAD_FILE='$ONNX_DOWNLOAD_FILE'"

# Extract architecture from platform string (e.g., linux/amd64 -> amd64)
ARCH=$(echo "$TARGETPLATFORM" | cut -d'/' -f2)
echo "DEBUG: ARCH='$ARCH'"

ONNX_TARGET_PLATFORM=$([ "$ARCH" == "arm64" ] && echo "aarch64" \
  || ([ "$ARCH" == "amd64" ] && echo "x64" || echo $ARCH))
echo "DEBUG: ONNX_TARGET_PLATFORM='$ONNX_TARGET_PLATFORM'"

if [[ $* == *"--gpu"* ]]; then
  ONNX_DOWNLOAD_FILE="$ONNX_DOWNLOAD_FILE-$ONNX_TARGET_PLATFORM-gpu-$ONNX_VERSION"
  echo "DEBUG: GPU mode - ONNX_DOWNLOAD_FILE='$ONNX_DOWNLOAD_FILE'"
else
  ONNX_DOWNLOAD_FILE="$ONNX_DOWNLOAD_FILE-$ONNX_TARGET_PLATFORM-$ONNX_VERSION"
  echo "DEBUG: CPU mode - ONNX_DOWNLOAD_FILE='$ONNX_DOWNLOAD_FILE'"
fi

# Download with retries and better error handling
DOWNLOAD_URL="https://github.com/microsoft/onnxruntime/releases/download/v${ONNX_VERSION}/${ONNX_DOWNLOAD_FILE}.tgz"
echo "DEBUG: Final DOWNLOAD_URL='$DOWNLOAD_URL'"
echo "Downloading ONNX Runtime from: $DOWNLOAD_URL"

# Try download with retries
for i in {1..3}; do
    if wget -q --timeout=30 --tries=2 -O "${ONNX_DOWNLOAD_FILE}.tgz" "$DOWNLOAD_URL"; then
        echo "Download successful"
        break
    else
        echo "Download attempt $i failed, retrying..."
        sleep 2
    fi
    if [ $i -eq 3 ]; then
        echo "Failed to download after 3 attempts"
        exit 1
    fi
done

# Extract the downloaded file
echo "Extracting ${ONNX_DOWNLOAD_FILE}.tgz"
tar -xzf "${ONNX_DOWNLOAD_FILE}.tgz"
rm -f "${ONNX_DOWNLOAD_FILE}.tgz"

# Move extracted directory to target location
if [ -d "$ONNX_DOWNLOAD_FILE" ]; then
    echo "Moving $ONNX_DOWNLOAD_FILE to $SAVE_PATH"
    mv "$ONNX_DOWNLOAD_FILE" "$SAVE_PATH"
    echo "ONNX Runtime installation completed successfully"
else
    echo "Error: Extracted directory $ONNX_DOWNLOAD_FILE not found"
    ls -la
    exit 1
fi
