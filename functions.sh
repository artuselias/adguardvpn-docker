#!/usr/bin/env bash

VAR_STORE="/vars.txt"

read_var() {
  local var_name=${1:?variable name is required}

  if [[ ! $var_name =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
    echo "Invalid variable name: $var_name" >&2
    return 1
  fi

  if [[ ! -f $VAR_STORE ]]; then
    return 1
  fi

  grep -m 1 "^${var_name}=" "$VAR_STORE" | cut -d '=' -f 2-
}

write_var() {
  local var_name=${1:?variable name is required}
  local new_value=${2-}
  local temp_file

  if [[ ! $var_name =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
    echo "Invalid variable name: $var_name" >&2
    return 1
  fi

  temp_file="${VAR_STORE}.$$"
  if [[ -f $VAR_STORE ]]; then
    awk -F= -v name="$var_name" '$1 != name' "$VAR_STORE" > "$temp_file"
  fi

  printf '%s=%s\n' "$var_name" "$new_value" >> "$temp_file"
  mv "$temp_file" "$VAR_STORE"
}

get_ip() {
  curl --fail --silent --show-error --connect-timeout 5 --max-time 5 \
    https://api.ipify.org
}

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

vpn_is_connected() {
  adguardvpn_cli status | grep -q '^Connected to '
}
