CPU_PKGS=() GPU_PKGS=() GPUS=() NVIDIA_ONLY=0

detect_hardware() {
  case $(awk -F': ' '/vendor_id/{print $2; exit}' /proc/cpuinfo) in
    GenuineIntel) CPU_PKGS=(intel-ucode) ;;
    AuthenticAMD) CPU_PKGS=(amd-ucode) ;;
  esac

  local cards
  cards=$(lspci -nn | grep -E 'VGA|3D controller|Display controller' || true)
  GPU_PKGS=(mesa)
  if grep -q '\[8086:' <<<"$cards"; then GPUS+=(intel); GPU_PKGS+=(vulkan-intel intel-media-driver); fi
  if grep -q '\[1002:' <<<"$cards"; then GPUS+=(amd);   GPU_PKGS+=(vulkan-radeon); fi
  if grep -q '\[10de:' <<<"$cards"; then
    GPUS+=(nvidia); GPU_PKGS+=(nvidia-open nvidia-utils egl-wayland)
    [[ ${#GPUS[@]} -eq 1 ]] && NVIDIA_ONLY=1
  fi
  # No known GPU (VM, unusual hardware): Mesa's software Vulkan, so an app that needs
  # vulkan-driver (zed) does not make pacstrap pick nvidia-utils, the first provider.
  (( ${#GPUS[@]} )) || GPU_PKGS+=(vulkan-swrast)
  return 0
}
