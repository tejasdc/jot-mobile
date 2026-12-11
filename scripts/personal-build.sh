# Shared by personal TestFlight archives and direct installs. Callers set repo and own cleanup.
# Nothing of the owner's may sit in a checkout between builds.
provisioned=("$repo/ios/HEXKeyboard/Jot/Provisioned" "$repo/ios/HEXMobile/Jot/Provisioned")
clear_provisioned() {
  for folder in "${provisioned[@]}"; do
    for name in jot-vocabulary.token jot-dictation.token jot-vocabulary.token.new jot-dictation.token.new my-style-guide.txt my-style-samples.txt; do
      if [[ -f "$folder/$name" ]]; then unlink "$folder/$name"; fi
    done
  done
}

provision_personal_build() {
  # Two credentials come from the server into his build only and are never committed: the
  # keyboard's for his vocabulary, and the app's for sending dictation records, which can only
  # write them. His writing guide goes with them. A build without them would silently not sync.
  fetch_credential() { # name, folder
    local file="$repo/$2/Jot/Provisioned/$1"
    mkdir -p "$(dirname "$file")"
    (umask 077; ssh -o BatchMode=yes "${JOT_SERVER:-remote-box}" cat "/etc/thinkering/$1" > "$file.new")
    [[ -s "$file.new" ]] || { echo "error: could not fetch $1 from the server" >&2; exit 1; }
    mv "$file.new" "$file"
  }
  fetch_credential jot-vocabulary.token ios/HEXKeyboard
  fetch_credential jot-dictation.token ios/HEXMobile
  for folder in "${provisioned[@]}"; do cp "$repo"/ios/personal/my-style-*.txt "$folder/"; done
}
