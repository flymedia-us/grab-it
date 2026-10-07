#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if (( $# < 2 || $# > 3 )) || [[ "$1" != video && "$1" != audio ]]; then
  print -u2 "Usage: scripts/test-public-samples.sh video|audio /absolute/private/evidence-folder [authorized-link-file]"
  exit 2
fi
sample_mode="$1"
sample_directory="$2"
sample_file="${3:-$PWD/REAL_LINK_SAMPLES.txt}"
if [[ "$sample_directory" != /* || ! -f "$sample_file" ]]; then
  print -u2 "Provide an absolute evidence folder and an existing authorized-link file."
  exit 2
fi
# Explicit opt-in: this is deliberately separate from default local-fixture CI.
export MD_SAMPLE_MODE="$sample_mode"
export MD_SAMPLE_DIRECTORY="$sample_directory"
export MD_SAMPLE_FILE="$sample_file"
exec scripts/test.sh --filter suppliedPublicLinks
