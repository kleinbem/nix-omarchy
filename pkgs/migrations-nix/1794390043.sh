#!/usr/bin/env bash
echo "Open text files in the default editor from every app"

# NixOS adapter of 1794390043: skip MIME updates when ~/.config/mimeapps.list
# is a read-only Home Manager symlink.
user_mimeapps="$HOME/.config/mimeapps.list"
if [[ -L $user_mimeapps && ! -w $(readlink -f -- "$user_mimeapps") ]]; then
  echo "Preserving read-only symlinked $user_mimeapps"
  exit 0
fi

omarchy-cmd-editor-mimetypes --unless-chosen
