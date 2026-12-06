#!/usr/bin/env bash
echo "Keep Neovim as the editor on existing installs now that new ones start with Plain"

# NixOS adapter of 1794341736: preserve the editor-state migration, and skip
# writing ~/.config/mimeapps.list when it is a read-only Home Manager symlink.
editor_file="$HOME/.local/state/omarchy/defaults/editor"
if [[ ! -s $editor_file ]]; then
  mkdir -p "$(dirname "$editor_file")"
  printf 'nvim\n' >"$editor_file"
fi

user_mimeapps="$HOME/.config/mimeapps.list"
if [[ -L $user_mimeapps && ! -w $(readlink -f -- "$user_mimeapps") ]]; then
  echo "Preserving read-only symlinked $user_mimeapps"
  exit 0
fi

types=(
  text/plain text/english text/x-makefile text/x-c++hdr text/x-c++src text/x-chdr text/x-csrc text/x-java
  text/x-moc text/x-pascal text/x-tcl text/x-tex application/x-shellscript text/x-c text/x-c++
  application/xml text/xml
)

chosen=""
for list in "$user_mimeapps" "$HOME/.local/share/applications/mimeapps.list"; do
  if [[ -f $list ]]; then
    chosen+=$(awk '/^\[/ { defaults = ($0 == "[Default Applications]") } defaults && /=/ { sub(/=.*/, ""); print }' "$list")$'\n'
  fi
done

missing=()
for type in "${types[@]}"; do
  grep -qxF "$type" <<<"$chosen" && continue
  missing+=("$type=nvim.desktop")
done
((${#missing[@]})) || exit 0

mkdir -p "$(dirname "$user_mimeapps")"
lines=$(printf '%s\n' "${missing[@]}")
if [[ -f $user_mimeapps ]] && grep -qxF "[Default Applications]" "$user_mimeapps"; then
  updated=$(awk -v lines="$lines" '{ print } $0 == "[Default Applications]" { print lines }' "$user_mimeapps")
else
  updated=$( ([[ -f $user_mimeapps ]] && cat "$user_mimeapps" && echo); printf '[Default Applications]\n%s' "$lines")
fi
printf '%s\n' "$updated" >"$user_mimeapps"
