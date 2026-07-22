# shellcheck shell=bash
# lib/gpu.sh — selection only

detect_gpu() {
  local info
  info=$(lspci 2>/dev/null | grep -Ei 'VGA|3D controller|Display' | head -1)
  GPU_INFO="${info#*: }"

  case "${GPU_INFO,,}" in
    *nvidia*)                 GPU_SUGGEST=nvidia ;;
    *amd*|*ati*|*radeon*)     GPU_SUGGEST=amd ;;
    *intel*)                  GPU_SUGGEST=intel ;;
    *vmware*|*virtio*|*qxl*|*"red hat"*|*virtualbox*) GPU_SUGGEST=vm ;;
    *)                        GPU_SUGGEST=vm ;;
  esac
}

gpu_label() {
  case "$1" in
    nvidia) echo "Nvidia — proprietary (nvidia-open)" ;;
    amd)    echo "AMD — open source (mesa)" ;;
    intel)  echo "Intel — open source (mesa)" ;;
    *)      echo "VM / other — basic mesa" ;;
  esac
}


detect_gpu
: "${GPU_KEY:=$GPU_SUGGEST}"

while true; do
  choice=$(gum choose \
    --header "GPU Drivers — detected: ${GPU_INFO:-unknown}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    --selected "$(gpu_label "$GPU_KEY")" \
    "Nvidia — proprietary (nvidia-open)" \
    "AMD — open source (mesa)" \
    "Intel — open source (mesa)" \
    "VM / other — basic mesa" \
    "← Back")

  case "$choice" in
    "Nvidia"*)   GPU_KEY=nvidia ;;
    "AMD"*)      GPU_KEY=amd ;;
    "Intel"*)    GPU_KEY=intel ;;
    "VM"*)       GPU_KEY=vm ;;
    "← Back"|"") return 0 ;;
  esac
done
