#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
package="$("$script_dir/build_installer.sh" --local)"
exec /usr/bin/open "$package"
