#!/usr/bin/env bash
set -euo pipefail
export MISE_TRUSTED_CONFIG_PATHS="$PWD"
mise exec -- swift build -Xswiftc -strict-concurrency=complete
mise exec -- swift test -Xswiftc -strict-concurrency=complete
mise run check_code
mise run check_documentation
