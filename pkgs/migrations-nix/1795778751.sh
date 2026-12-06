#!/usr/bin/env bash
echo "Enable hardware video decoding and encoding in Chromium-based browsers"

# NixOS adapter of 1795778751: skip read-only Home Manager symlinked flags.conf.
features=(
  AcceleratedVideoDecodeLinuxGL
  AcceleratedVideoDecodeLinuxZeroCopyGL
  AcceleratedVideoEncoder
)

for flags_file in "$HOME"/.config/{chromium,chrome,microsoft-edge-stable,brave,brave-origin}-flags.conf; do
  [[ -f $flags_file ]] || continue
  if [[ -L $flags_file && ! -w $(readlink -f -- "$flags_file") ]]; then
    echo "Preserving read-only symlinked $flags_file"
    continue
  fi

  for feature in "${features[@]}"; do
    args=$(sed -E 's/(^|[[:space:]])#.*$//' "$flags_file")

    if grep -Eq -- "(^|[[:space:]])--enable-features=([^[:space:]]*,)?$feature([,:<[:space:]]|\$)" <<<"$args"; then
      continue
    fi

    if grep -Eq -- '(^|[[:space:]])--enable-features=' <<<"$args"; then
      sed -i --follow-symlinks -E \
        -e "s/^(([^#]*[[:space:]])?--enable-features=[^[:space:]#]*)/\1,$feature/" \
        -e "s/--enable-features=,$feature/--enable-features=$feature/" "$flags_file"
    else
      if [[ -n $(tail -c1 "$flags_file") ]]; then
        echo >>"$flags_file"
      fi
      printf '%s\n' "--enable-features=$feature" >>"$flags_file"
    fi
  done
done
