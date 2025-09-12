# syntax=docker/dockerfile:1.4

FROM rust:1.79.0-bookworm as builder

ARG TARGETPLATFORM
ARG ONNXRUNTIME_VERSION
ARG GIT_V_TAG
ARG PROFILE=release
ARG FEATURES

RUN apt-get update && apt-get install -y llvm-dev libclang-dev clang cmake binutils \
    libblas-dev liblapack-dev libopenblas-dev

WORKDIR /usr/src/edge-runtime

# Copy only Cargo files first for better layer caching
COPY Cargo.toml Cargo.lock ./
COPY crates/*/Cargo.toml ./crates/

# Pre-build dependencies (cached layer)
RUN --mount=type=cache,target=/usr/local/cargo/registry,id=${TARGETPLATFORM} --mount=type=cache,target=/usr/src/edge-runtime/target,id=${TARGETPLATFORM} \
    mkdir -p crates/base/src crates/deno_facade/src crates/sb_env/src crates/sb_core/src crates/sb_fs/src crates/sb_module_loader/src crates/sb_worker_context/src && \
    echo "fn main() {}" > crates/base/src/main.rs && \
    echo "pub fn dummy() {}" > crates/deno_facade/src/lib.rs && \
    echo "pub fn dummy() {}" > crates/sb_env/src/lib.rs && \
    echo "pub fn dummy() {}" > crates/sb_core/src/lib.rs && \
    echo "pub fn dummy() {}" > crates/sb_fs/src/lib.rs && \
    echo "pub fn dummy() {}" > crates/sb_module_loader/src/lib.rs && \
    echo "pub fn dummy() {}" > crates/sb_worker_context/src/lib.rs && \
    echo "fn main() {}" > src/main.rs || echo "fn main() {}" > main.rs && \
    CARGO_BUILD_JOBS=$(nproc) GIT_V_TAG=${GIT_V_TAG} cargo build --profile ${PROFILE} --features "${FEATURES}" || true

# Now copy actual source and build
COPY . .
RUN --mount=type=cache,target=/usr/local/cargo/registry,id=${TARGETPLATFORM} --mount=type=cache,target=/usr/src/edge-runtime/target,id=${TARGETPLATFORM} \
    CARGO_BUILD_JOBS=$(nproc) GIT_V_TAG=${GIT_V_TAG} cargo build --profile ${PROFILE} --features "${FEATURES}" && \
    mv /usr/src/edge-runtime/target/${PROFILE}/edge-runtime /root

RUN objcopy --compress-debug-sections \
    --only-keep-debug \
    /root/edge-runtime \
    /root/edge-runtime.debug
RUN objcopy --strip-debug \
    --add-gnu-debuglink=/root/edge-runtime.debug \
    /root/edge-runtime


# Application runtime without ONNX
FROM debian:bookworm-slim as edge-runtime-base

RUN apt-get update && apt-get install -y libssl-dev \
    libblas-dev liblapack-dev libopenblas-dev \
    && rm -rf /var/lib/apt/lists/*

RUN apt-get remove -y perl && apt-get autoremove -y

COPY --from=builder /root/edge-runtime /usr/local/bin/edge-runtime
COPY --from=builder /root/edge-runtime.debug /usr/local/bin/edge-runtime.debug


# ONNX Runtime provider
# Application runtime with ONNX
FROM builder as ort
RUN ./scripts/install_onnx.sh $ONNXRUNTIME_VERSION linux $TARGETPLATFORM /root/onnxruntime


# ONNX Runtime CUDA provider
# Application runtime with ONNX CUDA
FROM builder as ort-cuda
RUN ./scripts/install_onnx.sh $ONNXRUNTIME_VERSION linux $TARGETPLATFORM /root/onnxruntime --gpu


# With CUDA
FROM nvidia/cuda:11.8.0-cudnn8-runtime-ubuntu22.04 as edge-runtime-cuda

COPY --from=edge-runtime-base /usr/local/bin/edge-runtime /usr/local/bin/edge-runtime
COPY --from=builder /root/edge-runtime.debug /usr/local/bin/edge-runtime.debug
COPY --from=ort-cuda /root/onnxruntime/lib/libonnxruntime.so* /usr/lib

ENV NVIDIA_VISIBLE_DEVICES=all
ENV NVIDIA_DRIVER_CAPABILITIES=compute,utility

ENTRYPOINT ["edge-runtime"]


# Base
FROM edge-runtime-base as edge-runtime
COPY --from=ort /root/onnxruntime/lib/libonnxruntime.so* /usr/lib

ENTRYPOINT ["edge-runtime"]
